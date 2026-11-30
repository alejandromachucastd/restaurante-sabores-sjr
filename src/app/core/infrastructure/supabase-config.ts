export interface SupabasePublicConfig {
  url: string;
  anonKey: string;
}

/**
 * Public browser configuration. The anon key is designed to be exposed in the
 * frontend; the service role key must never be placed here.
 */
export const SUPABASE_CONFIG: SupabasePublicConfig = {
  url: 'https://btphplidpvdltapsbiec.supabase.co',
  anonKey: 'sb_publishable_GADg0J-Fg1189L8hiFCoJg_xynYHpCi',
};

export function isSupabaseConfigured(): boolean {
  return Boolean(SUPABASE_CONFIG.url && SUPABASE_CONFIG.anonKey);
}
