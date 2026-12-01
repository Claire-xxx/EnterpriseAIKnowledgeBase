from fastapi import FastAPI

app = FastAPI(title="Enterprise AI Knowledge Base API")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}
