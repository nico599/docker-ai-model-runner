// Chat state
let chatHistory = JSON.parse(localStorage.getItem('pantheon-chat') || '[]');
let currentConversation = [];
let currentSessionId = null;

// Initialize
function init() {
  createNewSession();
  renderHistory();
  if (chatHistory.length > 0) {
    loadConversation(0);
  } else {
    addMessage('ai', 'Welcome, brave adventurer. What shall we discuss today?');
  }
}

// Create a new server-side session
async function createNewSession() {
  try {
    const resp = await fetch('/api/session', { method: 'POST' });
    const data = await resp.json();
    currentSessionId = data.session_id;
    console.log(`Created session: ${currentSessionId}`);
  } catch (e) {
    console.error('Failed to create session:', e);
    currentSessionId = null; // Fallback: server will create a session
  }
}

// Load a conversation from history
function loadConversation(index) {
  currentConversation = chatHistory[index]?.messages || [];
  currentSessionId = chatHistory[index]?.session_id;
  renderMessages();
}

// Save current conversation to history
function saveToHistory() {
  if (currentConversation.length === 0) return;
  
  const firstPrompt = currentConversation.find(m => m.role === 'user')?.content || 'Conversation';
  const preview = firstPrompt.substring(0, 50);
  
  const existing = chatHistory.findIndex(h => h.session_id === currentSessionId);
  if (existing !== -1) {
    chatHistory.splice(existing, 1);
  }
  
  chatHistory.unshift({
    messages: currentConversation,
    session_id: currentSessionId,
    timestamp: new Date().toLocaleString(),
    preview: preview
  });
  
  if (chatHistory.length > 20) chatHistory.pop();
  localStorage.setItem('pantheon-chat', JSON.stringify(chatHistory));
  renderHistory();
}

// Render history panel
function renderHistory() {
  const list = document.getElementById('historyList');
  list.innerHTML = '';
  
  chatHistory.forEach((conv, i) => {
    const div = document.createElement('div');
    div.className = 'history-item';
    div.textContent = conv.preview;
    div.onclick = () => loadConversation(i);
    list.appendChild(div);
  });
}

// Render messages
function renderMessages() {
  const container = document.getElementById('messages');
  container.innerHTML = '';
  
  currentConversation.forEach(msg => {
    const div = document.createElement('div');
    div.className = `message ${msg.role}`;
    
    const bubble = document.createElement('div');
    bubble.className = 'message-bubble';
    bubble.textContent = msg.content;
    
    div.appendChild(bubble);
    container.appendChild(div);
  });
  
  // Scroll to bottom
  container.scrollTop = container.scrollHeight;
}

// Add message to conversation
function addMessage(role, content) {
  currentConversation.push({ role, content });
  renderMessages();
}

// Generate response
async function gen() {
  const prompt = document.getElementById('prompt').value.trim();
  const max = parseInt(document.getElementById('max').value || '128', 10);
  
  if (!prompt) return;
  
  // Add user message
  addMessage('user', prompt);
  document.getElementById('prompt').value = '';
  
  // Show loading
  const btn = document.getElementById('go');
  btn.disabled = true;
  btn.textContent = 'Thinking...';
  
  addMessage('ai', '⟳ Waiting for response...');
  
  try {
    // Start new session if needed
    if (!currentSessionId) {
      await createNewSession();
    }
    
    const resp = await fetch('/api/generate', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ 
        prompt, 
        max_tokens: max,
        session_id: currentSessionId
      }),
    });
    
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    
    const data = await resp.json();
    const output = data.output || data.error || 'No response received.';
    
    // Update session ID (server might have created one)
    if (data.session_id) {
      currentSessionId = data.session_id;
    }
    
    // Remove loading message
    currentConversation.pop();
    
    // Add AI response
    addMessage('ai', output);
    saveToHistory();
    
  } catch (e) {
    currentConversation.pop();
    addMessage('ai', `⚠️ Error: ${e.message}`);
  } finally {
    btn.disabled = false;
    btn.textContent = 'Send';
  }
}

// Handle Enter key
function handleKeyPress(e) {
  if (e.key === 'Enter' && !e.shiftKey) {
    e.preventDefault();
    gen();
  }
}

// Clear history
function clearHistory() {
  if (confirm('Clear all chat history?')) {
    chatHistory = [];
    currentConversation = [];
    createNewSession();
    localStorage.removeItem('pantheon-chat');
    renderHistory();
    addMessage('ai', 'History cleared. Ready for a new adventure!');
  }
}

// Initialize on load
window.addEventListener('load', init);
