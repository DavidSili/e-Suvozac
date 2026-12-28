@echo off
setlocal
cd /d "%~dp0.."
where uv >nul || (echo Potreban je uv za Python. & goto failed)
if not exist .tools\trainer\Scripts\python.exe uv venv --python 3.12 .tools\trainer || goto failed
set "PY=.tools\trainer\Scripts\python.exe"
set "INDEX=cpu"
where nvidia-smi >nul 2>nul && set "INDEX=cu128"
uv pip install --python "%PY%" torch==2.8.0 torchvision==0.23.0 --index-url https://download.pytorch.org/whl/%INDEX% || goto failed
uv pip install --python "%PY%" ultralytics==8.3.228 onnx==1.19.1 onnxruntime==1.22.1 numpy==2.2.6 opencv-python==4.12.0.88 torch==2.8.0 torchvision==0.23.0 || goto failed
if not exist .tools\yolo11n.pt curl.exe -fL --remove-on-error -o .tools\yolo11n.pt https://github.com/ultralytics/assets/releases/download/v8.3.0/yolo11n.pt || goto failed
"%PY%" -c "import torch,onnx,onnxruntime,ultralytics;print(torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU')" || goto failed
echo Trening je spreman.
pause
exit /b 0
:failed
echo Instalacija nije zavrsena.
pause
exit /b 1
