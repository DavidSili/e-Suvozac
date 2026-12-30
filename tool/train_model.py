"""Local worker launched only by the lab. All weights and paths are local."""
import hashlib
import json
import math
import os
import shutil
import sys
import time
import traceback
from pathlib import Path

os.environ.update(YOLO_OFFLINE="true", YOLO_AUTOINSTALL="false", YOLO_VERBOSE="false",
                  YOLO_CONFIG_DIR=str(Path.cwd() / "config"), MPLBACKEND="Agg")
job = Path.cwd()
fonts = job / "config" / "Ultralytics"
fonts.mkdir(parents=True, exist_ok=True)
arial = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / "arial.ttf"
if arial.exists():
    shutil.copyfile(arial, fonts / "Arial.ttf")
config = json.loads((job / "job.json").read_text(encoding="utf8"))
state = dict(stage="Pokretanje", epoch=0, pid=os.getpid(), history=[])


def update(**values):
    state.update(values)
    tmp = job / "progress.tmp"
    tmp.write_text(json.dumps(state, allow_nan=False), encoding="utf8")
    for retry in range(10):
        try:
            tmp.replace(job / "progress.json")
            break
        except PermissionError:
            if retry == 9:
                raise
            time.sleep(.1)


class Cancelled(Exception):
    pass


def check(*_):
    if (job / "stop").exists():
        raise Cancelled()


def metrics(result):
    values = dict(zip(["precision", "recall", "map50", "map"], result.box.mean_results()))
    return {k: round(float(v), 6) if math.isfinite(v) else None for k, v in values.items()}


def epoch_end(trainer):
    check()
    epoch = trainer.epoch + 1
    if epoch <= state["epoch"]:
        return
    row = metrics(trainer.validator.metrics)
    row["epoch"] = epoch
    state["history"].append(row)
    best = trainer.stopper.best_epoch
    update(epoch=epoch, latest=row, bestEpoch=best, stale=epoch-best)


def run():
    update(stage="Učitavanje biblioteka")
    import numpy as np
    import torch
    import onnx
    import onnxruntime as ort
    from ultralytics import YOLO, settings
    settings.update({"sync": False, "wandb": False, "comet": False, "mlflow": False,
                     "clearml": False, "hub": False})
    device = 0 if torch.cuda.is_available() else "cpu"
    if device == "cpu":
        torch.set_num_threads(min(os.cpu_count() or 2, 6))
    data = Path(config["dataset"])
    manifest = json.loads((data / "manifest.json").read_text(encoding="utf8"))
    names = [c["id"] for c in manifest["catalog"]]
    if len(names) != 76 or not all(manifest["objects"][s] for s in ("train", "val")):
        raise ValueError("Potreban je označen skup za trening i validaciju.")
    update(stage="Trening", device=torch.cuda.get_device_name(0) if device == 0 else "CPU")
    check()
    model = YOLO(config["weights"])
    model.add_callback("on_train_batch_end", check)
    model.add_callback("on_fit_epoch_end", epoch_end)
    common = dict(data=str(data / "data.yaml"), device=device, workers=0,
                  batch=config["batch"], imgsz=640, plots=False, verbose=False,
                  project=str(job), exist_ok=True)
    # Mirroring changes arrows, digits and the meaning of left/right signs.
    model.train(**common, name="fit", epochs=config["epochs"], fliplr=0, flipud=0,
                amp=False, patience=config.get("patience", 20), seed=42, save=True, mosaic=0.0)
    check()
    best = job / "fit" / "weights" / "best.pt"
    split = "test" if manifest["objects"]["test"] else "val"
    update(stage="Provera na istom skupu", split=split,
           earlyStopped=state["epoch"] < config["epochs"])
    for key, weights in [("previous", config.get("parentWeights")), ("current", best)]:
        if not weights:
            continue
        check()
        candidate = YOLO(str(weights))
        if key == "previous" and list(candidate.names.values()) in (names[:56], names[:57], names[:59], names[:60], names[:64]):
            continue  # Older models lack some classes needed for evaluation.
        if list(candidate.names.values()) != names:
            raise ValueError("Različit redosled klasa.")
        candidate.add_callback("on_val_batch_end", check)
        result = candidate.val(**common, name=key, split=split)
        update(**{key: metrics(result)})
        del candidate
    check()
    update(stage="Izvoz za Android")
    exported = YOLO(str(best)).export(format="onnx", imgsz=640, batch=1, dynamic=False,
                                      simplify=False, nms=False, opset=17, device="cpu")
    net = onnx.load(exported)
    onnx.checker.check_model(net)
    onnx.helper.set_model_props(net, {"esuvozac": "v1", "classes": ",".join(names)})
    model_bytes = net.SerializeToString()
    session = ort.InferenceSession(model_bytes, providers=["CPUExecutionProvider"])
    x = session.get_inputs()[0]
    if x.shape != [1, 3, 640, 640] or len(session.get_outputs()) != 1:
        raise ValueError("Nepodržan ulaz modela.")
    output = session.run(None, {x.name: np.zeros(x.shape, dtype=np.float32)})[0]
    if output.shape != (1, len(names)+4, 8400) or not np.isfinite(output).all():
        raise ValueError("Neispravan izlaz modela.")
    digest = hashlib.sha256(model_bytes).hexdigest()
    header = ("ESUV1\n" + digest + "\n" + ",".join(names) + "\n").encode("ascii")
    if len(header)+len(model_bytes) > 38089296:
        raise ValueError("Model je prevelik za mobilni uvoz.")
    check()
    (job / "model.esmodel").write_bytes(header + model_bytes)
    update(stage="Završeno", status="done", sha256=digest, size=len(header)+len(model_bytes))


if __name__ == "__main__":
    try:
        run()
    except Cancelled:
        update(stage="Prekinuto", status="cancelled")
    except Exception as error:
        traceback.print_exc()
        update(stage="Greška", status="failed", error=str(error)[:600])
        sys.exit(1)
