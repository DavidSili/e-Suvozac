"""Compare two local ESUV1 models on an imported archive, without changing any labels."""
import argparse
import hashlib
import json
import pathlib as pl

import cv2
import numpy as np
import onnxruntime as ort

p = pl.Path(__file__).resolve().parents[1] / '.tools/training'


def read(f):
    return json.loads(f.read_text('utf8'))


parser = argparse.ArgumentParser()
parser.add_argument('batch', type=int, nargs='?', help='Broj ZIP paketa (podrazumevano poslednji)')
parser.add_argument('--panel', action='store_true')
args = parser.parse_args()
batch = args.batch
if args.panel:
    d = pl.Path.cwd()
    p = d.parents[1]
    request = read(d/'request.json')
    batch = request['batch']
archives = list(read(p / 'archives.json'))
if batch is None:
    batch = len(archives)
if not (args.panel and batch == 0) and not 1 <= batch <= len(archives):
    parser.error('Nepoznat paket')
runs = sorted(r for r in (p/'runs').iterdir() if (r/'model.esmodel').is_file()
              and read(r/'progress.json').get('status') == 'done')
if not args.panel and len(runs) < 2:
    parser.error('Potrebna su dva završena treninga.')
new = runs[-1]
job = read(new/'job.json')
old = next((r for r in runs[:-1] if r.name == job.get('parent')), runs[-2] if len(runs)>1 else new)
if args.panel:
    old, new = [next(r for r in runs if r.name == request[key]) for key in ('old','new')]
    job = read(new/'job.json')
else:
    d = p.parents[1]/'temp'/f'replay-{batch}-{new.name}'
d.mkdir(exist_ok=True)
m = read(p/'exports'/job['source']/'manifest.json')
parts = {f['key']: f for f in m['manifest']}
opts = ort.SessionOptions()
opts.intra_op_num_threads = 4
nets = []
for run in dict.fromkeys((old, new)):
    magic, digest, names, model = (run/'model.esmodel').read_bytes().split(b'\n', 3)
    if magic != b'ESUV1' or digest.decode() != hashlib.sha256(model).hexdigest():
        raise ValueError('Neispravan paket')
    nets.append((ort.InferenceSession(model,opts,providers=['CPUExecutionProvider']),names.decode().split(',')))




def overlap(a, b):
    x, y, w, h = a
    X, Y, W, H = b
    i = max(0, min(x+w, X+W)-max(x, X)) * max(0, min(y+h, Y+H)-max(y, Y))
    return i / (w*h + W*H - i)


def detect(net, labels, tensor, scale, dx, dy, width, height):
    # Match the app's threshold and class-independent suppression.
    pred = net.run(None, {net.get_inputs()[0].name: tensor})[0][0]
    scores = pred[4:].max(0)
    hits = []
    for j in np.argsort(-scores):
        if scores[j] < .4:
            break
        x, y, w, h = map(float, pred[:4, j])
        x = (x-dx-w/2)/scale
        y = (y-dy-h/2)/scale
        box = [max(0, x), max(0, y), min(width, x+w/scale)-max(0, x),
               min(height, y+h/scale)-max(0, y)]
        if min(box[2:]) < 4 or any(overlap(box, hit['box']) > .45 for hit in hits):
            continue
        hits.append(dict(code=labels[pred[4:, j].argmax()], score=round(float(scores[j]), 4),
                         box=[round(z, 2) for z in box]))
        if len(hits) == 12:
            break
    return hits


frames = sorted((read(f) for f in (p/'frames').glob('*.json')), key=lambda f: f['time'])
numbers = {archive: i for i, archive in enumerate(archives, 1)}
frames = [f for f in frames if f.get('hits') and f['archive'] in numbers
          and (batch == 0 or f['archive'] == archives[batch-1])]
out = []
print(f'0/{len(frames)}', flush=True)
for f in frames:
    k = f['key']
    part = parts.get(k, {})
    path = p/'images'/(k+f['ext'])
    im = cv2.imdecode(np.fromfile(path, np.uint8), cv2.IMREAD_COLOR)
    if im is None:
        raise ValueError(str(path))
    h, w = im.shape[:2]
    s = 640/max(h, w)
    dx, dy = (640-w*s)/2, (640-h*s)/2
    img = cv2.warpAffine(im, np.float32([[s, 0, dx], [0, s, dy]]), (640, 640),
                         borderValue=(114, 114, 114))
    t = cv2.dnn.blobFromImage(img, 1/255, swapRB=True)
    predictions = [detect(net, labels, t, s, dx, dy, w, h) for net, labels in nets]
    out.append(dict(key=k, ext=f['ext'], n=f['number'], batch=numbers[f['archive']],
                    part=part.get('part', 'unlabeled'), old=predictions[0], new=predictions[-1],
                    truth=part.get('annotations', [])))
    if len(out) % 10 == 0 or len(out) == len(frames):
        print(f'{len(out)}/{len(frames)}', flush=True)
if not out:
    parser.error('Paket nema jedinstvenih kadrova.')
(d/'results.json').write_text(json.dumps(out), 'utf8')
if args.panel:
    raise SystemExit(0)

template = pl.Path(__file__).with_name('replay.html').read_text('utf8')
payload = dict(batch=batch, old=old.name, new=new.name, frames=out,
               labels={c['id']: c['title'] for c in m['catalog']})
(d/'pregled.html').write_text(template.replace('/*DATA*/',json.dumps(payload).replace('<',r'\u003c')), 'utf8')
print(d/'pregled.html')
