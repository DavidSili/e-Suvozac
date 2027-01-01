"""Local worker launched only by the lab. All weights and paths are local."""
import hashlib
import json
import math
import os
import shutil
import sys
import tempfile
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
resume = '--resume' in sys.argv
if resume:
    previous = json.loads((job / "progress.json").read_text(encoding="utf8"))
    for key in ("epoch", "history", "latest", "bestEpoch", "stale"):
        if key in previous:
            state[key] = previous[key]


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


def dataset_names(manifest):
    if not all(manifest["objects"].get(s, 0) > 0 for s in ("train", "val")):
        raise ValueError("Potreban je označen skup za trening i validaciju.")
    names = [c["id"] for c in manifest["catalog"]]
    if not names or len(set(names)) != len(names) or any(
            c["index"] != i for i, c in enumerate(manifest["catalog"])):
        raise ValueError("Neispravan katalog klasa. Ponovi izvoz za YOLO.")
    return names


def evaluate(data, names, split, options):
    from ultralytics import YOLO

    def measure(model, key, dataset):
        check()
        model.add_callback("on_val_batch_end", check)
        result = model.val(**dict(options, data=str(dataset)), name=key, split=split)
        scores = {int(i): round(float(ap), 6)
                  for i, ap in zip(result.box.ap_class_index, result.box.ap)}
        return metrics(result), scores, [int(n) for n in result.nt_per_class]

    current = YOLO(str(job / "fit" / "weights" / "best.pt"))
    if list(current.names.values()) != names:
        raise ValueError("Katalog modela ne odgovara skupu.")
    full, new_ap, counts = measure(current, "current", data / "data.yaml")
    output = dict(current=full, objects=sum(counts))
    if not config.get("parentWeights"):
        return output
    old = YOLO(config["parentWeights"])
    size = len(old.names)
    if list(old.names.values()) != names[:size]:
        raise ValueError("Različit redosled klasa.")
    if not sum(counts[:size]):
        return dict(output, comparisonNote="Nema oznaka iz zajedničkih kategorija.")
    if size == len(names):
        previous, old_ap, old_counts = measure(old, "previous", data / "data.yaml")
        output["previous"] = previous
        shared = full
    else:
        # Keep even images whose only labels are new. Never change the export.
        import yaml
        with tempfile.TemporaryDirectory(dir=job) as tmp:
            root = Path(tmp)
            images, labels = root / "images" / split, root / "labels" / split
            images.mkdir(parents=True)
            labels.mkdir(parents=True)
            for image in (data / "images" / split).iterdir():
                if image.suffix.lower() not in (".jpg", ".png"):
                    continue
                check()
                try:
                    os.link(image, images / image.name)
                except OSError:
                    shutil.copyfile(image, images / image.name)
                filename = image.stem + ".txt"
                lines = (data / "labels" / split / filename).read_text().splitlines()
                (labels / filename).write_text("".join(
                    line + "\n" for line in lines if line.strip() and int(line.split()[0]) < size))

            def subset(model, key):
                spec = root / (key + ".yaml")
                folder = "images/" + split
                spec.write_text(yaml.safe_dump(dict(path=root.as_posix(), train=folder,
                                val=folder, test=folder, names=model.names)), encoding="utf8")
                return measure(model, key, spec)

            previous, old_ap, old_counts = subset(old, "shared_old")
            shared, new_ap, new_counts = subset(current, "shared_new")
            if new_counts[:size] != counts[:size]:
                raise ValueError("Neusklađene oznake novog modela.")
    if old_counts != counts[:size]:
        raise ValueError("Neusklađene oznake prethodnog modela.")
    rows = [dict(code=names[i], count=n, previous=old_ap[i], current=new_ap[i])
            for i, n in enumerate(old_counts) if n]
    output["comparison"] = dict(previous=previous, current=shared, rows=rows,
                                objects=sum(old_counts), categories=size)
    return output


def run(compare_only=False):
    data = Path(config["dataset"])
    manifest = json.loads((data / "manifest.json").read_text(encoding="utf8"))
    names = dataset_names(manifest)
    if compare_only:
        if state.get("status") != "done":
            raise ValueError("Poređenje je dostupno samo za završeni trening.")
        import torch
        options = dict(device=0 if torch.cuda.is_available() else "cpu",
                       workers=0, batch=config["batch"], imgsz=640, plots=False,
                       verbose=False, project=str(job), exist_ok=True)
        update(**evaluate(data, names, state["split"], options))
        return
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
    update(stage="Trening", device=torch.cuda.get_device_name(0) if device == 0 else "CPU")
    check()
    model = YOLO(str(job / "fit" / "weights" / "last.pt") if resume else config["weights"])
    if resume:
        def restore(trainer):
            if trainer.start_epoch != state["epoch"] or trainer.save_dir.resolve() != (job / "fit").resolve():
                raise ValueError("Kontrolna tačka ne odgovara istoriji treninga.")
            trainer.stopper.best_epoch = state.get("bestEpoch", 0)
            trainer.stopper.best_fitness = trainer.best_fitness
        model.add_callback("on_pretrain_routine_end", restore)
    model.add_callback("on_train_batch_end", check)
    model.add_callback("on_fit_epoch_end", epoch_end)
    common = dict(data=str(data / "data.yaml"), device=device, workers=0,
                  batch=config["batch"], imgsz=640, plots=False, verbose=False,
                  project=str(job), exist_ok=True)
    # Mirroring changes arrows, digits and the meaning of left/right signs.
    model.train(**common, name="fit", epochs=config["epochs"], resume=resume, fliplr=0, flipud=0,
                amp=False, patience=config.get("patience", 20), seed=42, save=True, mosaic=0.0)
    check()
    best = job / "fit" / "weights" / "best.pt"
    split = "test" if manifest["objects"]["test"] else "val"
    update(stage="Provera na istom skupu", split=split,
           earlyStopped=state["epoch"] < config["epochs"])
    update(**evaluate(data, names, split, common))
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
    if "--compare-only" in sys.argv:
        state = json.loads((job / "progress.json").read_text(encoding="utf8"))
        run(compare_only=True)
        sys.exit(0)
    try:
        run()
    except Cancelled:
        update(stage="Prekinuto", status="cancelled")
    except Exception as error:
        traceback.print_exc()
        update(stage="Greška", status="failed", error=str(error)[:600])
        sys.exit(1)
