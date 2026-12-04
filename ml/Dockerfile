# ai-cyber-range ML API. The model is trained during the build (fixed seed -> same model).
FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY features.py train.py app.py ./
RUN python train.py > /app/train.log && useradd -r -u 10001 mlapi && chown -R mlapi /app
USER mlapi
EXPOSE 8000
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
