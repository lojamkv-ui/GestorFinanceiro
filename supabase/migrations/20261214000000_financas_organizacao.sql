-- Finanças compartilhadas por organização: um acervo único, visível a todos os membros.

create table if not exists public.financas (
  org_id        uuid primary key references public.organizacoes(id) on delete cascade,
  dados         jsonb not null default '{}'::jsonb,
  atualizado_em timestamptz not null default now(),
  atualizado_por text
);

alter table public.financas enable row level security;
revoke all on public.financas from anon, authenticated;

-- devolve o acervo da organização do usuário da sessão (null se ainda não existe)
create or replace function public.ler_financas(p_token uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios; v jsonb;
begin
  me := public._exige_sessao(p_token);
  select dados into v from public.financas where org_id = me.org_id;
  return v;
end $$;

-- grava o acervo da organização (última gravação prevalece)
create or replace function public.salvar_financas(p_token uuid, p_dados jsonb)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  insert into public.financas(org_id, dados, atualizado_em, atualizado_por)
  values (me.org_id, coalesce(p_dados, '{}'::jsonb), now(), me.nome)
  on conflict (org_id) do update
    set dados = excluded.dados, atualizado_em = now(), atualizado_por = excluded.atualizado_por;
end $$;

revoke execute on function public.ler_financas(uuid) from public;
revoke execute on function public.salvar_financas(uuid, jsonb) from public;
grant execute on function public.ler_financas(uuid), public.salvar_financas(uuid, jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
