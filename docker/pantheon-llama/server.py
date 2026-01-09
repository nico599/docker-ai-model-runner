from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from typing import Optional
import requests
import logging
import uuid
from datetime import datetime

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI()
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Server-side conversation storage
conversations = {}  # session_id -> list of messages
MAX_MESSAGES = 20  # Keep last 20 messages per session
SYSTEM_PROMPT = """You are an experienced RPG game master and mystical companion. You:
- Remember everything the user tells you about themselves, their character, and their world
- Stay immersed in the fantasy setting
- Provide engaging, creative responses
- Reference previous details naturally in conversation
- Adapt your tone to match the user's mood and story
"""


class GenRequest(BaseModel):
    prompt: str
    max_tokens: int = 128
    session_id: Optional[str] = None


@app.post('/api/generate')
def generate(req: GenRequest):
    # Create or use existing session
    session_id = req.session_id or str(uuid.uuid4())
    if session_id not in conversations:
        conversations[session_id] = []
    
    history = conversations[session_id]
    
    logger.info(f"Session {session_id}: User prompt (context: {len(history)} messages)")
    
    # Build context from recent conversation history
    context = SYSTEM_PROMPT + "\n\n"
    for msg in history[-MAX_MESSAGES:]:
        if msg['role'] == 'user':
            context += f"User: {msg['content']}\n"
        else:
            context += f"Assistant: {msg['content']}\n"
    
    # Add current prompt
    full_prompt = context + f"User: {req.prompt}\nAssistant:"
    
    # Forward to llama-server
    backend_url = "http://localhost:8081/completion"
    payload = {
        "prompt": full_prompt,
        "n_predict": req.max_tokens,
    }
    
    try:
        resp = requests.post(backend_url, json=payload, timeout=600)
        resp.raise_for_status()
        result = resp.json()
        output = result.get('content', '').strip()
        
        logger.info(f"Session {session_id}: Generated {len(output)} chars")
        
        # Store in conversation history
        history.append({'role': 'user', 'content': req.prompt})
        history.append({'role': 'assistant', 'content': output})
        
        # Keep only recent messages
        if len(history) > MAX_MESSAGES * 2:
            history = history[-(MAX_MESSAGES * 2):]
            conversations[session_id] = history
        
        return {
            "output": output,
            "tokens_predicted": result.get('tokens_predicted', 0),
            "session_id": session_id,
        }
    except requests.exceptions.RequestException as e:
        logger.error(f"llama-server request failed: {e}")
        raise HTTPException(status_code=502, detail=f'llama-server failed: {e}')


@app.post('/api/session')
def create_session():
    """Create a new conversation session"""
    session_id = str(uuid.uuid4())
    conversations[session_id] = []
    return {"session_id": session_id}


@app.delete('/api/session/{session_id}')
def delete_session(session_id: str):
    """Clear a conversation session"""
    if session_id in conversations:
        del conversations[session_id]
    return {"status": "deleted"}


import os

# Serve the static web client
if os.path.isdir('/opt/web'):
    app.mount('/', StaticFiles(directory='/opt/web', html=True), name='web')


if __name__ == '__main__':
    import uvicorn
    uvicorn.run('server:app', host='0.0.0.0', port=8080)

