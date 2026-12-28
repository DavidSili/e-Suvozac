@echo off
cd /d "%~dp0.."
for %%P in (onnxruntime-node sharp yauzl) do if not exist .tools\yolotest\node_modules\%%P\package.json (
  call npm.cmd install --prefix .tools\yolotest --ignore-scripts --no-audit --no-fund onnxruntime-node@1.22.0 sharp@0.34.5 yauzl@3.2.0 || goto done
)
if not exist .tools\road23.onnx (
  curl.exe -fL --remove-on-error -o .tools\road23.onnx https://huggingface.co/kenantabak/yolo26s-highway-traffic-signs-23class-tr/resolve/main/best.onnx || goto done
)
if not exist .tools\tiny.onnx (
  curl.exe -fL --remove-on-error -o .tools\tiny.onnx https://huggingface.co/tinylens/traffic-sign-light-detector-small/resolve/main/onnx/model_quantized.onnx || goto done
)
node tool\lab-server.cjs --open
if not errorlevel 1 exit /b 0
:done
pause
