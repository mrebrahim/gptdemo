import { createClient } from '@supabase/supabase-js'

export const supabase = createClient(
  import.meta.env.VITE_SUPABASE_URL || 'https://oxwdtbqnckuprnhvcsim.supabase.co',
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || 'sb_publishable_0l9cCqhjLIoxJJuzONaRAw_lLWZWih8'
)

export const money = value => new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 2 }).format(Number(value || 0))
export const shipping = subtotal => subtotal >= 100 ? 0 : 9
export const readLocal = (key, fallback) => { try { return JSON.parse(localStorage.getItem(key)) ?? fallback } catch { return fallback } }
export const writeLocal = (key, value) => localStorage.setItem(key, JSON.stringify(value))
