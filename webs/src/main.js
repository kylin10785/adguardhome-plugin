import { createApp } from 'vue'
import App from './App.vue'
import './tokens.css'

function mount() {
  const el = document.getElementById('agh_app_v2')
  if (!el || el.dataset.mounted) return
  el.dataset.mounted = '1'
  createApp(App).mount(el)
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', mount)
} else {
  mount()
}
