"""
Universal proxy: Anthropic (Claude Code) + OpenAI (Codex) -> DeepSeek.
Reads API key from DEEPSEEK_API_KEY environment variable.
"""
import json
import os
import httpx
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, StreamingResponse

DEEPSEEK_ANTHROPIC = "https://api.deepseek.com/anthropic"
DEEPSEEK_OPENAI   = "https://api.deepseek.com"
PORT = int(os.environ.get("CLAUDE_PROXY_PORT", "4001"))
TOKEN = os.environ.get("DEEPSEEK_API_KEY", "")

if not TOKEN:
    raise RuntimeError("DEEPSEEK_API_KEY environment variable is not set")

app = FastAPI()

HEADERS = {"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"}

MODELS = [
    {"id": "deepseek-v4-pro",   "type": "model", "display_name": "DeepSeek V4 Pro",   "created_at": "2025-01-01T00:00:00Z"},
    {"id": "deepseek-v4-flash", "type": "model", "display_name": "DeepSeek V4 Flash", "created_at": "2025-01-01T00:00:00Z"},
]

def model_list_openai():
    return {"object": "list", "data": [{"id": m["id"], "object": "model", "created": 1700000000, "owned_by": "deepseek"} for m in MODELS]}

def model_list_anthropic():
    return {"data": MODELS, "has_more": False, "first_id": MODELS[0]["id"], "last_id": MODELS[-1]["id"]}

async def _proxy(request: Request, base_url: str, path: str):
    method = request.method
    url = f"{base_url}/{path}"
    body = None
    if method in ("POST", "PUT", "PATCH"):
        body = await request.json()
    if body:
        r = httpx.request(method, url, headers=HEADERS, json=body, timeout=600)
    else:
        r = httpx.request(method, url, headers=HEADERS, timeout=600)
    try:
        return JSONResponse(r.json(), r.status_code)
    except Exception:
        return JSONResponse({"text": r.text}, r.status_code)


# Anthropic routes (Claude Code)
@app.api_route("/v1/messages", methods=["POST"])
async def anthropic_messages(request: Request):
    body = await request.json()
    msgs = body.get("messages", [])
    system_blocks, cleaned = [], []
    for m in msgs:
        if m.get("role") == "system":
            content = m.get("content", "")
            if isinstance(content, str):
                system_blocks.append({"type": "text", "text": content})
            elif isinstance(content, list):
                system_blocks.extend(content)
        else:
            cleaned.append(m)
    body["messages"] = cleaned
    if system_blocks and not body.get("system"):
        body["system"] = system_blocks
    body.pop("stream", None)
    r = httpx.post(f"{DEEPSEEK_ANTHROPIC}/v1/messages",
                   headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json", "anthropic-version": "2023-06-01"},
                   json=body, timeout=600)
    try:
        return JSONResponse(r.json(), r.status_code)
    except Exception:
        return JSONResponse({"text": r.text}, r.status_code)


# Codex Responses API -> DeepSeek Chat Completions
def _build_chat_body(body):
    """Convert Responses API body to Chat Completions body."""
    messages = []
    inst = body.get("instructions", "")
    if isinstance(inst, list):
        new_parts = []
        for part in inst:
            ptype = part.get("type", "")
            if ptype in ("input_text", "output_text"):
                part["type"] = "text"
            new_parts.append(part)
        inst = new_parts
    if inst:
        messages.append({"role": "system", "content": inst})
    for item in body.get("input", []):
        role = item.get("role", "user")
        if role == "developer":
            role = "system"
        content = item.get("content", "")
        if isinstance(content, list):
            new_parts = []
            for part in content:
                ptype = part.get("type", "")
                if ptype in ("input_text", "output_text"):
                    part["type"] = "text"
                new_parts.append(part)
            content = new_parts
        messages.append({"role": role, "content": content})

    chat_body = {"model": body.get("model", "deepseek-v4-flash"), "messages": messages}
    if "tools" in body:
        tools = body["tools"]
        normalized = []
        for t in tools:
            if t.get("type", "") not in ("function", "namespace"):
                continue
            if t.get("type") == "namespace":
                continue
            if "function" not in t:
                normalized.append({"type": "function", "function": t})
            else:
                normalized.append(t)
        chat_body["tools"] = normalized
    if "tool_choice" in body:
        chat_body["tool_choice"] = body["tool_choice"]
    if body.get("max_output_tokens"):
        chat_body["max_tokens"] = body["max_output_tokens"]
    if "reasoning" in body and isinstance(body["reasoning"], dict):
        chat_body["reasoning_effort"] = body["reasoning"].get("effort", "medium")
    return chat_body, messages


def _non_stream_response(data):
    """Convert non-streaming Chat Completions response to Responses API format."""
    choice = data["choices"][0]["message"]
    output = []
    if choice.get("content"):
        output.append({
            "type": "message",
            "role": "assistant",
            "content": [{"type": "output_text", "text": choice["content"]}],
            "status": "completed"
        })
    for tc in choice.get("tool_calls", []):
        fn = tc.get("function", {})
        if isinstance(fn.get("arguments"), str):
            try: fn["arguments"] = json.loads(fn["arguments"])
            except: pass
        output.append({
            "id": tc.get("id", ""),
            "type": "function_call",
            "call_id": tc.get("id", ""),
            "name": fn.get("name", ""),
            "arguments": fn.get("arguments", ""),
            "status": "completed"
        })
    return {
        "id": data.get("id", ""),
        "object": "response",
        "created_at": data.get("created", 0),
        "model": data.get("model", ""),
        "output": output,
        "usage": data.get("usage", {"input_tokens": 0, "output_tokens": 0})
    }


async def _stream_responses_sse(chat_body, resp_id):
    """Stream Chat Completions SSE -> Responses API SSE."""
    yield f'event: response.created\ndata: {{"type":"response.created","response":{{"id":"{resp_id}","object":"response"}}}}\n\n'
    content_acc = ""
    async with httpx.AsyncClient(timeout=600) as client:
        async with client.stream("POST", f"{DEEPSEEK_OPENAI}/v1/chat/completions",
                                  headers=HEADERS, json=chat_body) as r:
            if r.status_code != 200:
                t = await r.aread()
                yield f'data: {{"error":"{r.status_code}"}}\n\n'
                return
            async for line in r.aiter_lines():
                if not line.startswith("data: ") or line == "data: [DONE]":
                    continue
                try:
                    chunk = json.loads(line[6:])
                except:
                    continue
                delta = chunk.get("choices", [{}])[0].get("delta", {})
                content = delta.get("content", "")
                if content:
                    content_acc += content
                    d = json.dumps({"type": "response.output_text.delta", "delta": content})
                    yield f"event: response.output_text.delta\ndata: {d}\n\n"
                elif delta.get("tool_calls"):
                    pass
                if chunk.get("choices", [{}])[0].get("finish_reason"):
                    usage = chunk.get("usage", {"prompt_tokens": 0, "completion_tokens": 0})
                    resp = {
                        "id": resp_id,
                        "object": "response",
                        "model": chat_body.get("model", ""),
                        "output": [{"type": "message", "role": "assistant",
                                     "content": [{"type": "output_text", "text": content_acc}],
                                     "status": "completed"}],
                        "usage": {"input_tokens": usage.get("prompt_tokens", 0),
                                   "output_tokens": usage.get("completion_tokens", 0)}
                    }
                    d = json.dumps({"type": "response.completed", "response": resp})
                    yield f"event: response.completed\ndata: {d}\n\n"
                    yield "data: [DONE]\n\n"


@app.api_route("/v1/responses", methods=["POST"])
@app.api_route("/responses", methods=["POST"])
async def responses_api(request: Request):
    import uuid
    body = await request.json()
    chat_body, messages = _build_chat_body(body)

    if body.get("stream"):
        chat_body["stream"] = True
        resp_id = f"resp_{uuid.uuid4().hex[:12]}"
        return StreamingResponse(_stream_responses_sse(chat_body, resp_id),
                                  media_type="text/event-stream")

    r = httpx.post(f"{DEEPSEEK_OPENAI}/v1/chat/completions",
                   headers=HEADERS, json=chat_body, timeout=600)
    try:
        data = r.json()
    except Exception:
        return JSONResponse({"text": r.text}, r.status_code)
    if r.status_code != 200:
        return JSONResponse(data, r.status_code)
    return JSONResponse(_non_stream_response(data), 200)


@app.api_route("/v1/chat/completions", methods=["POST"])
@app.api_route("/chat/completions", methods=["POST"])
async def openai_chat(request: Request):
    return await _proxy(request, DEEPSEEK_OPENAI, "v1/chat/completions")


@app.get("/v1/models")
@app.get("/models")
async def list_models(request: Request):
    accept = request.headers.get("accept", "")
    if "anthropic" in accept.lower():
        return model_list_anthropic()
    return model_list_openai()

@app.get("/v1/models/{model_id}")
@app.get("/models/{model_id}")
async def get_model(model_id: str):
    for m in MODELS:
        if m["id"] == model_id:
            return m
    return JSONResponse({"error": {"type": "not_found_error", "message": f"Model {model_id} not found"}}, 404)


@app.get("/health")
async def health():
    return {"ok": True}


@app.api_route("/{path:path}", methods=["GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"])
async def catch_all(request: Request, path: str):
    return await _proxy(request, DEEPSEEK_OPENAI, path)


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=PORT)
