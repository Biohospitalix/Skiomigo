FROM python:3.13-alpine
WORKDIR /app
COPY --chmod=0644 scores.py /app/scores.py
RUN chmod 0755 /app && mkdir /data && chown 10001:10001 /data
USER 10001:10001
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
CMD ["python3", "/app/scores.py"]
