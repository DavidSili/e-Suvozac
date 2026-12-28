@echo off
cd /d "%~dp0.."
if not exist .tools\yolotest\node_modules\onnxruntime-node\package.json (
  call npm.cmd install --prefix .tools\yolotest --ignore-scripts --no-audit --no-fund onnxruntime-node@1.22.0 || goto done
)
if not exist .tools\road23.onnx (
  curl.exe -fL --remove-on-error -o .tools\road23.onnx https://huggingface.co/kenantabak/yolo26s-highway-traffic-signs-23class-tr/resolve/main/best.onnx || goto done
)
if not exist .tools\tiny.onnx (
  curl.exe -fL --remove-on-error -o .tools\tiny.onnx https://huggingface.co/tinylens/traffic-sign-light-detector-small/resolve/main/onnx/model_quantized.onnx || goto done
)
node tool\lab-server.cjs
:done
pause
