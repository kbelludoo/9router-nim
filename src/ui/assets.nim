# 9Router Nim Dashboard UI Assets (Embedded)

const DASHBOARD_HTML* = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>9Router - AI Gateway & Token Saver</title>
  <style>
    :root {
      --bg: #0f172a;
      --card: #1e293b;
      --border: #334155;
      --primary: #3b82f6;
      --primary-hover: #2563eb;
      --success: #10b981;
      --text: #f8fafc;
      --text-muted: #94a3b8;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }
    body { background-color: var(--bg); color: var(--text); padding: 24px; }
    .container { max-width: 1100px; margin: 0 auto; }
    header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 24px; padding-bottom: 16px; border-bottom: 1px solid var(--border); }
    .logo-area { display: flex; align-items: center; gap: 12px; }
    .logo-badge { background: linear-gradient(135deg, #3b82f6, #8b5cf6); padding: 6px 12px; border-radius: 8px; font-weight: bold; font-size: 1.1rem; }
    .status-pill { background: rgba(16, 185, 129, 0.2); color: var(--success); padding: 4px 10px; border-radius: 20px; font-size: 0.85rem; font-weight: 500; display: inline-flex; align-items: center; gap: 6px; }
    .status-pill::before { content: ""; width: 8px; height: 8px; border-radius: 50%; background: var(--success); }
    .grid-stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 16px; margin-bottom: 24px; }
    .stat-card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 16px; }
    .stat-title { font-size: 0.85rem; color: var(--text-muted); margin-bottom: 6px; text-transform: uppercase; letter-spacing: 0.5px; }
    .stat-value { font-size: 1.8rem; font-weight: bold; }
    .stat-sub { font-size: 0.8rem; color: var(--success); margin-top: 4px; }
    .tabs { display: flex; gap: 8px; margin-bottom: 16px; border-bottom: 1px solid var(--border); padding-bottom: 8px; }
    .tab-btn { background: none; border: none; color: var(--text-muted); padding: 8px 16px; border-radius: 6px; cursor: pointer; font-size: 0.95rem; font-weight: 500; }
    .tab-btn.active { background: var(--card); color: var(--primary); }
    .card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 20px; margin-bottom: 24px; }
    .card-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 16px; }
    .card-title { font-size: 1.2rem; font-weight: 600; }
    table { width: 100%; border-collapse: collapse; text-align: left; }
    th { color: var(--text-muted); font-size: 0.85rem; padding: 10px; border-bottom: 1px solid var(--border); text-transform: uppercase; }
    td { padding: 12px 10px; border-bottom: 1px solid var(--border); font-size: 0.95rem; }
    .btn { background: var(--primary); color: white; border: none; padding: 8px 16px; border-radius: 6px; cursor: pointer; font-weight: 500; transition: background 0.2s; }
    .btn:hover { background: var(--primary-hover); }
    .btn-danger { background: #ef4444; }
    .btn-danger:hover { background: #dc2626; }
    input, select { background: #0f172a; border: 1px solid var(--border); color: var(--text); padding: 8px 12px; border-radius: 6px; width: 100%; margin-bottom: 12px; }
    .form-group { margin-bottom: 12px; }
    .form-label { display: block; font-size: 0.85rem; color: var(--text-muted); margin-bottom: 4px; }
    .endpoint-box { background: #0b1120; border: 1px solid #1e293b; padding: 12px; border-radius: 8px; font-family: monospace; font-size: 0.9rem; margin-top: 8px; display: flex; justify-content: space-between; align-items: center; }
  </style>
</head>
<body>
  <div class="container">
    <header>
      <div class="logo-area">
        <div class="logo-badge">9Router Nim Core</div>
        <div class="status-pill">Gateway Running on :20128</div>
      </div>
      <div>
        <span style="font-size: 0.85rem; color: var(--text-muted);">Engine: Nim 2.2.12 + MBVM-DB (Zero-Alloc)</span>
      </div>
    </header>

    <div class="grid-stats">
      <div class="stat-card">
        <div class="stat-title">Total Requests</div>
        <div class="stat-value" id="stat-requests">0</div>
        <div class="stat-sub">100% Availability</div>
      </div>
      <div class="stat-card">
        <div class="stat-title">Prompt / Completion Tokens</div>
        <div class="stat-value" id="stat-tokens">0 / 0</div>
        <div class="stat-sub" id="stat-total-tokens">Total: 0 tokens</div>
      </div>
      <div class="stat-card">
        <div class="stat-title">RTK Token Saver</div>
        <div class="stat-value" style="color: var(--success);" id="stat-saved">Active</div>
        <div class="stat-sub">20-40% Cost Reduction</div>
      </div>
      <div class="stat-card">
        <div class="stat-title">Estimated Cost</div>
        <div class="stat-value" id="stat-cost">$0.00</div>
        <div class="stat-sub">Calculated via MBVM Engine</div>
      </div>
    </div>

    <div class="card">
      <div class="card-header">
        <div class="card-title">Quick Connect (CLI & Tools)</div>
      </div>
      <p style="color: var(--text-muted); font-size: 0.9rem; margin-bottom: 12px;">
        Configure your AI tools (Claude Code, Cursor, Codex, OpenCode, Cline) to route through 9Router:
      </p>
      <div class="endpoint-box">
        <span>export ANTHROPIC_BASE_URL="http://127.0.0.1:20128"</span>
        <button class="btn" onclick="navigator.clipboard.writeText('http://127.0.0.1:20128')">Copy</button>
      </div>
      <div class="endpoint-box">
        <span>export OPENAI_BASE_URL="http://127.0.0.1:20128/v1"</span>
        <button class="btn" onclick="navigator.clipboard.writeText('http://127.0.0.1:20128/v1')">Copy</button>
      </div>
    </div>

    <div class="tabs">
      <button class="tab-btn active" onclick="switchTab('providers')">Provider Connections</button>
      <button class="tab-btn" onclick="switchTab('combos')">Model Combos & CSR Graph</button>
      <button class="tab-btn" onclick="switchTab('keys')">API Keys</button>
      <button class="tab-btn" onclick="switchTab('settings')">Settings</button>
    </div>

    <!-- Providers Tab -->
    <div id="tab-providers" class="card">
      <div class="card-header">
        <div class="card-title">Configured Provider Accounts</div>
        <button class="btn" onclick="showAddProviderModal()">+ Add Provider Account</button>
      </div>
      <table>
        <thead>
          <tr>
            <th>Provider</th>
            <th>Name / Account</th>
            <th>Auth Type</th>
            <th>Priority</th>
            <th>Status</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody id="providers-list">
          <tr><td colspan="6" style="text-align:center; color: var(--text-muted);">No provider connections configured yet. Click '+ Add Provider Account'.</td></tr>
        </tbody>
      </table>
    </div>

    <!-- Combos Tab -->
    <div id="tab-combos" class="card" style="display: none;">
      <div class="card-header">
        <div class="card-title">Model Combos (CSR Fallback Graph)</div>
        <button class="btn" onclick="showAddComboModal()">+ Create Combo</button>
      </div>
      <table>
        <thead>
          <tr>
            <th>Combo Name</th>
            <th>Strategy</th>
            <th>Fallback Models Chain</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody id="combos-list">
          <tr><td colspan="4" style="text-align:center; color: var(--text-muted);">No combos defined. Click '+ Create Combo'.</td></tr>
        </tbody>
      </table>
    </div>

    <!-- Keys Tab -->
    <div id="tab-keys" class="card" style="display: none;">
      <div class="card-header">
        <div class="card-title">Client API Keys</div>
        <button class="btn" onclick="createKey()">+ Generate API Key</button>
      </div>
      <table>
        <thead>
          <tr>
            <th>Key</th>
            <th>Name</th>
            <th>Created</th>
            <th>Status</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody id="keys-list">
          <tr><td colspan="5" style="text-align:center; color: var(--text-muted);">No keys generated. Local mode allows unrestricted local requests.</td></tr>
        </tbody>
      </table>
    </div>

    <!-- Settings Tab -->
    <div id="tab-settings" class="card" style="display: none;">
      <div class="card-header">
        <div class="card-title">Gateway Settings</div>
        <button class="btn" onclick="saveSettings()">Save Changes</button>
      </div>
      <div class="form-group">
        <label class="form-label">Require API Key for Requests</label>
        <select id="setting-require-key">
          <option value="false">Disabled (Allow local clients without key)</option>
          <option value="true">Enabled (Strict key authentication)</option>
        </select>
      </div>
      <div class="form-group">
        <label class="form-label">RTK Real-Time Token Saver</label>
        <select id="setting-rtk">
          <option value="true">Enabled (Auto-compress tool outputs 20-40%)</option>
          <option value="false">Disabled</option>
        </select>
      </div>
      <div class="form-group">
        <label class="form-label">Combo Routing Engine</label>
        <select id="setting-engine">
          <option value="mbvm-csr">MBVM-DB CSR Graph (Zero-Alloc Nanosecond BFS)</option>
          <option value="standard">Standard Fallback</option>
        </select>
      </div>
    </div>
  </div>

  <script>
    function switchTab(name) {
      document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
      event.target.classList.add('active');
      ['providers', 'combos', 'keys', 'settings'].forEach(t => {
        document.getElementById('tab-' + t).style.display = (t === name) ? 'block' : 'none';
      });
    }

    async function refreshData() {
      try {
        const usageRes = await fetch('/api/usage');
        if (usageRes.ok) {
          const u = await usageRes.json();
          document.getElementById('stat-requests').innerText = u.totalRequests || 0;
          document.getElementById('stat-tokens').innerText = (u.totalPromptTokens || 0) + ' / ' + (u.totalCompletionTokens || 0);
          document.getElementById('stat-total-tokens').innerText = 'Total: ' + (u.totalTokens || 0) + ' tokens';
          document.getElementById('stat-cost').innerText = '$' + (u.totalCost || 0).toFixed(4);
        }

        const provRes = await fetch('/api/providers');
        if (provRes.ok) {
          const list = await provRes.json();
          const tbody = document.getElementById('providers-list');
          if (list && list.length > 0) {
            tbody.innerHTML = list.map(p => `
              <tr>
                <td><strong>${p.provider}</strong></td>
                <td>${p.name || '-'}</td>
                <td>${p.authType}</td>
                <td>${p.priority}</td>
                <td><span style="color:var(--success)">Active</span></td>
                <td><button class="btn btn-danger" onclick="deleteProvider('${p.id}')">Delete</button></td>
              </tr>
            `).join('');
          }
        }
      } catch (e) {
        console.error("Refresh error:", e);
      }
    }

    async function deleteProvider(id) {
      if (confirm('Delete this provider connection?')) {
        await fetch('/api/providers/' + id, { method: 'DELETE' });
        refreshData();
      }
    }

    refreshData();
    setInterval(refreshData, 5000);
  </script>
</body>
</html>"""
