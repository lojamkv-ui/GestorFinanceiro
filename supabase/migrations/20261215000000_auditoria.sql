-- Auditoria: expiração de sessão, limite de tentativas de login, validação de tamanho do acervo, índices.

create table if not exists public.tentativas_login (
  chave         text primary key,              -- org_id:login
  falhas        int not null default 0,
  bloqueado_ate timestamptz
);
alter table public.tentativas_login enable row level security;
revoke all on public.tentativas_login from anon, authenticated;

create index if not exists usuarios_org_idx on public.usuarios (org_id);
create index if not exists sessoes_usuario_idx on public.sessoes (usuario_id);

-- sessão expira em 30 dias
create or replace function public._exige_sessao(p_token uuid)
returns public.usuarios
language plpgsql security definer set search_path = public, extensions as $$
declare v public.usuarios;
begin
  select u.* into v
  from public.sessoes s join public.usuarios u on u.id = s.usuario_id
  where s.token = p_token and u.status = 'ativo' and s.criado_em > now() - interval '30 days';
  if not found then
    raise exception 'Sessão expirada. Entre novamente.';
  end if;
  return v;
end $$;

-- login com bloqueio após 5 senhas erradas (15 minutos)
-- a senha errada devolve {erro} (e não exceção) para que o contador seja gravado
create or replace function public.entrar(p_org_id uuid, p_login text, p_senha text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_user  public.usuarios;
  v_login text := regexp_replace(lower(coalesce(p_login, '')), '\s+', '', 'g');
  v_chave text := p_org_id::text || ':' || v_login;
  v_t     public.tentativas_login;
  v_min   int;
begin
  delete from public.tentativas_login where chave = v_chave and bloqueado_ate <= now();
  select * into v_t from public.tentativas_login where chave = v_chave;
  if found and v_t.bloqueado_ate is not null then
    v_min := ceil(extract(epoch from (v_t.bloqueado_ate - now())) / 60);
    raise exception 'Muitas tentativas erradas. Aguarde % minuto(s) e tente de novo.', v_min;
  end if;

  select * into v_user from public.usuarios where org_id = p_org_id and login = v_login;
  if not found then raise exception 'Usuário não encontrado nesta organização.'; end if;

  if v_user.senha_hash is null then
    if length(coalesce(p_senha, '')) < 6 then
      raise exception 'Primeiro acesso: defina uma senha com pelo menos 6 caracteres.';
    end if;
    update public.usuarios set senha_hash = crypt(p_senha, gen_salt('bf'))
    where id = v_user.id returning * into v_user;
  elsif v_user.senha_hash <> crypt(coalesce(p_senha, ''), v_user.senha_hash) then
    insert into public.tentativas_login(chave, falhas) values (v_chave, 1)
    on conflict (chave) do update set
      falhas = public.tentativas_login.falhas + 1,
      bloqueado_ate = case when public.tentativas_login.falhas + 1 >= 5
                           then now() + interval '15 minutes' else null end;
    return jsonb_build_object('erro', 'Senha incorreta.');
  end if;

  delete from public.tentativas_login where chave = v_chave;

  if v_user.status = 'pendente' then
    raise exception 'Seu acesso ainda aguarda aprovação do administrador da organização.';
  end if;
  return public._abrir_sessao(v_user);
end $$;

-- acervo com validação básica
create or replace function public.salvar_financas(p_token uuid, p_dados jsonb)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Dados inválidos.';
  end if;
  if length(p_dados::text) > 2000000 then
    raise exception 'Acervo grande demais (limite de 2 MB).';
  end if;
  insert into public.financas(org_id, dados, atualizado_em, atualizado_por)
  values (me.org_id, p_dados, now(), me.nome)
  on conflict (org_id) do update
    set dados = excluded.dados, atualizado_em = now(), atualizado_por = excluded.atualizado_por;
end $$;

notify pgrst, 'reload schema';
