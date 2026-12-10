-- Log de movimentações do Gestor Financeiro
create table if not exists public.movimentacoes_log (
  id              uuid primary key default gen_random_uuid(),
  usuario_id      text not null,
  usuario_nome    text not null,
  acao            text not null,          -- criar | editar | excluir | pagamento
  entidade        text not null,          -- renda | fixa | compra | agiota | parcela
  descricao       text not null default '',
  valor           numeric(14,2),
  mes_referencia  text,                   -- YYYY-MM
  detalhes        jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now()
);

create index if not exists movimentacoes_log_usuario_idx
  on public.movimentacoes_log (usuario_id, created_at desc);

alter table public.movimentacoes_log enable row level security;

-- ATENÇÃO: o app não tem login. Estas políticas deixam a chave publicável
-- ler e gravar o log. Qualquer pessoa com a chave pode fazer o mesmo.
-- Para restringir, é preciso autenticação (Supabase Auth) e políticas por usuário.
create policy "anon pode inserir logs"
  on public.movimentacoes_log for insert
  to anon, authenticated
  with check (true);

create policy "anon pode ler logs"
  on public.movimentacoes_log for select
  to anon, authenticated
  using (true);
