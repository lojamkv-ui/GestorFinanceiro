-- Vincula cada movimentação à organização
alter table public.movimentacoes_log add column if not exists org_id text;
create index if not exists movimentacoes_log_org_idx on public.movimentacoes_log (org_id, created_at desc);
