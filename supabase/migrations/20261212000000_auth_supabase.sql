-- Organizações, usuários e sessões no Supabase.
-- Tabelas sem acesso direto: tudo passa pelas funções abaixo.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.organizacoes (
  id        uuid primary key default gen_random_uuid(),
  nome      text not null,
  id_local  text unique,                       -- id do navegador antigo (migração)
  criado_em timestamptz not null default now()
);

create table if not exists public.usuarios (
  id        uuid primary key default gen_random_uuid(),
  org_id    uuid not null references public.organizacoes(id) on delete cascade,
  nome      text not null,
  login     text not null,
  senha_hash text,                             -- null = primeiro acesso (migrado sem senha)
  admin     boolean not null default false,    -- primeiro usuário da organização
  status    text not null default 'pendente' check (status in ('ativo', 'pendente')),
  id_local  text unique,
  criado_em timestamptz not null default now(),
  unique (org_id, login)
);

create table if not exists public.sessoes (
  token      uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuarios(id) on delete cascade,
  criado_em  timestamptz not null default now()
);

alter table public.organizacoes enable row level security;
alter table public.usuarios     enable row level security;
alter table public.sessoes      enable row level security;
revoke all on public.organizacoes, public.usuarios, public.sessoes from anon, authenticated;

-- ---------- auxiliares ----------
create or replace function public._exige_sessao(p_token uuid)
returns public.usuarios
language plpgsql security definer set search_path = public, extensions as $$
declare v public.usuarios;
begin
  select u.* into v
  from public.sessoes s join public.usuarios u on u.id = s.usuario_id
  where s.token = p_token and u.status = 'ativo';
  if not found then
    raise exception 'Sessão expirada. Entre novamente.';
  end if;
  return v;
end $$;

create or replace function public._user_json(u public.usuarios)
returns jsonb
language sql immutable as $$
  select jsonb_build_object('id', u.id, 'orgId', u.org_id, 'nome', u.nome, 'login', u.login,
    'admin', u.admin, 'status', u.status, 'id_local', u.id_local)
$$;

create or replace function public._abrir_sessao(u public.usuarios)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_token uuid; v_org public.organizacoes;
begin
  insert into public.sessoes(usuario_id) values (u.id) returning token into v_token;
  select * into v_org from public.organizacoes where id = u.org_id;
  return jsonb_build_object('token', v_token, 'usuario', public._user_json(u),
    'org', jsonb_build_object('id', v_org.id, 'nome', v_org.nome));
end $$;

-- ---------- acesso ----------
create or replace function public.listar_organizacoes()
returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nome', nome) order by nome), '[]'::jsonb)
  from public.organizacoes
$$;

create or replace function public.criar_organizacao(p_org_nome text, p_admin_nome text, p_login text, p_senha text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_org uuid; v_user public.usuarios;
        v_login text := regexp_replace(lower(coalesce(p_login, '')), '\s+', '', 'g');
begin
  if btrim(coalesce(p_org_nome, '')) = '' or btrim(coalesce(p_admin_nome, '')) = '' then
    raise exception 'Informe o nome da organização e o seu nome.';
  end if;
  if length(v_login) < 3 then raise exception 'O usuário precisa ter pelo menos 3 caracteres.'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa ter pelo menos 6 caracteres.'; end if;

  insert into public.organizacoes(nome) values (btrim(p_org_nome)) returning id into v_org;
  insert into public.usuarios(org_id, nome, login, senha_hash, admin, status)
  values (v_org, btrim(p_admin_nome), v_login, crypt(p_senha, gen_salt('bf')), true, 'ativo')
  returning * into v_user;
  return public._abrir_sessao(v_user);
end $$;

create or replace function public.entrar(p_org_id uuid, p_login text, p_senha text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_user public.usuarios;
        v_login text := regexp_replace(lower(coalesce(p_login, '')), '\s+', '', 'g');
begin
  select * into v_user from public.usuarios where org_id = p_org_id and login = v_login;
  if not found then raise exception 'Usuário não encontrado nesta organização.'; end if;

  if v_user.senha_hash is null then
    if length(coalesce(p_senha, '')) < 6 then
      raise exception 'Primeiro acesso: defina uma senha com pelo menos 6 caracteres.';
    end if;
    update public.usuarios set senha_hash = crypt(p_senha, gen_salt('bf'))
    where id = v_user.id returning * into v_user;
  elsif v_user.senha_hash <> crypt(coalesce(p_senha, ''), v_user.senha_hash) then
    raise exception 'Senha incorreta.';
  end if;

  if v_user.status = 'pendente' then
    raise exception 'Seu acesso ainda aguarda aprovação do administrador da organização.';
  end if;
  return public._abrir_sessao(v_user);
end $$;

create or replace function public.solicitar_acesso(p_org_id uuid, p_nome text, p_login text, p_senha text)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare v_login text := regexp_replace(lower(coalesce(p_login, '')), '\s+', '', 'g');
begin
  if not exists (select 1 from public.organizacoes where id = p_org_id) then
    raise exception 'Escolha a organização.';
  end if;
  if btrim(coalesce(p_nome, '')) = '' then raise exception 'Informe seu nome.'; end if;
  if length(v_login) < 3 then raise exception 'O usuário precisa ter pelo menos 3 caracteres.'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa ter pelo menos 6 caracteres.'; end if;
  if exists (select 1 from public.usuarios where org_id = p_org_id and login = v_login) then
    raise exception 'Esse usuário já existe ou está pendente nesta organização.';
  end if;
  insert into public.usuarios(org_id, nome, login, senha_hash, admin, status)
  values (p_org_id, btrim(p_nome), v_login, crypt(p_senha, gen_salt('bf')), false, 'pendente');
end $$;

create or replace function public.sessao_atual(p_token uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  return jsonb_build_object('token', p_token, 'usuario', public._user_json(me),
    'org', (select jsonb_build_object('id', id, 'nome', nome) from public.organizacoes where id = me.org_id));
end $$;

create or replace function public.sair(p_token uuid)
returns void
language sql security definer set search_path = public as $$
  delete from public.sessoes where token = p_token
$$;

create or replace function public.listar_membros(p_token uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  return coalesce((
    select jsonb_agg(public._user_json(x) order by x.nome)
    from public.usuarios x
    where x.org_id = me.org_id and (me.admin or x.status = 'ativo')
  ), '[]'::jsonb);
end $$;

-- ---------- administração (só o administrador da organização) ----------
create or replace function public.aprovar_usuario(p_token uuid, p_user_id uuid)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if not me.admin then raise exception 'Só o administrador aprova usuários.'; end if;
  update public.usuarios set status = 'ativo'
  where id = p_user_id and org_id = me.org_id and status = 'pendente';
  if not found then raise exception 'Solicitação não encontrada.'; end if;
end $$;

create or replace function public.recusar_usuario(p_token uuid, p_user_id uuid)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if not me.admin then raise exception 'Só o administrador recusa solicitações.'; end if;
  delete from public.usuarios
  where id = p_user_id and org_id = me.org_id and status = 'pendente';
  if not found then raise exception 'Solicitação não encontrada.'; end if;
end $$;

create or replace function public.remover_usuario(p_token uuid, p_user_id uuid)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if not me.admin then raise exception 'Só o administrador remove usuários.'; end if;
  if p_user_id = me.id then raise exception 'Você não pode remover a si mesmo.'; end if;
  delete from public.usuarios where id = p_user_id and org_id = me.org_id;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

create or replace function public.alterar_senha(p_token uuid, p_atual text, p_nova text)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if me.senha_hash <> crypt(coalesce(p_atual, ''), me.senha_hash) then
    raise exception 'Senha atual incorreta.';
  end if;
  if length(coalesce(p_nova, '')) < 6 then raise exception 'A nova senha precisa ter pelo menos 6 caracteres.'; end if;
  update public.usuarios set senha_hash = crypt(p_nova, gen_salt('bf')) where id = me.id;
end $$;

-- ---------- migração dos dados guardados no navegador ----------
-- Idempotente: pula o que já foi importado (id_local).
create or replace function public.migrar_dados_locais(p_dados jsonb)
returns int
language plpgsql security definer set search_path = public, extensions as $$
declare o jsonb; u jsonb; v_org uuid; n int := 0;
        v_login text;
begin
  for o in select value from jsonb_array_elements(coalesce(p_dados -> 'orgs', '[]'::jsonb)) loop
    if not exists (select 1 from public.organizacoes where id_local = o ->> 'id') then
      insert into public.organizacoes(nome, id_local) values (o ->> 'nome', o ->> 'id');
      n := n + 1;
    end if;
  end loop;

  for u in select value from jsonb_array_elements(coalesce(p_dados -> 'usuarios', '[]'::jsonb)) loop
    select id into v_org from public.organizacoes where id_local = u ->> 'orgId';
    if v_org is null then continue; end if;
    v_login := regexp_replace(lower(coalesce(u ->> 'login', u ->> 'nome', '')), '\s+', '', 'g');
    if length(v_login) < 3 then continue; end if;
    if exists (select 1 from public.usuarios where id_local = u ->> 'id') then continue; end if;
    if exists (select 1 from public.usuarios where org_id = v_org and login = v_login) then continue; end if;

    insert into public.usuarios(org_id, nome, login, senha_hash, admin, status, id_local)
    values (v_org, coalesce(u ->> 'nome', v_login), v_login, null,
            coalesce((u ->> 'admin')::boolean, false),
            case when u ->> 'status' = 'pendente' then 'pendente' else 'ativo' end,
            u ->> 'id');
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------- permissões ----------
revoke execute on all functions in schema public from public;
grant execute on function
  public.listar_organizacoes(),
  public.criar_organizacao(text, text, text, text),
  public.entrar(uuid, text, text),
  public.solicitar_acesso(uuid, text, text, text),
  public.sessao_atual(uuid),
  public.sair(uuid),
  public.listar_membros(uuid),
  public.aprovar_usuario(uuid, uuid),
  public.recusar_usuario(uuid, uuid),
  public.remover_usuario(uuid, uuid),
  public.alterar_senha(uuid, text, text),
  public.migrar_dados_locais(jsonb)
to anon, authenticated;

notify pgrst, 'reload schema';
