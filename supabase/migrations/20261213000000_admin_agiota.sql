-- Função agiota (desativada por padrão) e redefinição de senha pelo administrador

alter table public.organizacoes add column if not exists agiota_ativo boolean not null default false;

-- sessão e organização passam a informar se a função agiota está ativa
create or replace function public._abrir_sessao(u public.usuarios)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_token uuid; v_org public.organizacoes;
begin
  insert into public.sessoes(usuario_id) values (u.id) returning token into v_token;
  select * into v_org from public.organizacoes where id = u.org_id;
  return jsonb_build_object('token', v_token, 'usuario', public._user_json(u),
    'org', jsonb_build_object('id', v_org.id, 'nome', v_org.nome, 'agiota_ativo', v_org.agiota_ativo));
end $$;

create or replace function public.sessao_atual(p_token uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  return jsonb_build_object('token', p_token, 'usuario', public._user_json(me),
    'org', (select jsonb_build_object('id', id, 'nome', nome, 'agiota_ativo', agiota_ativo)
            from public.organizacoes where id = me.org_id));
end $$;

create or replace function public.admin_redefinir_senha(p_token uuid, p_user_id uuid, p_nova text)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios;
begin
  me := public._exige_sessao(p_token);
  if not me.admin then raise exception 'Só o administrador redefine senhas.'; end if;
  if length(coalesce(p_nova, '')) < 6 then raise exception 'A nova senha precisa ter pelo menos 6 caracteres.'; end if;
  if not exists (select 1 from public.usuarios where id = p_user_id and org_id = me.org_id) then
    raise exception 'Usuário não encontrado.';
  end if;
  update public.usuarios set senha_hash = crypt(p_nova, gen_salt('bf')) where id = p_user_id;
  delete from public.sessoes where usuario_id = p_user_id;   -- encerra as sessões abertas dele
end $$;

create or replace function public.admin_definir_agiota(p_token uuid, p_ativo boolean)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.usuarios; v_ativo boolean;
begin
  me := public._exige_sessao(p_token);
  if not me.admin then raise exception 'Só o administrador altera as funções da organização.'; end if;
  update public.organizacoes set agiota_ativo = coalesce(p_ativo, false)
  where id = me.org_id returning agiota_ativo into v_ativo;
  return jsonb_build_object('agiota_ativo', v_ativo);
end $$;

revoke execute on function public.admin_redefinir_senha(uuid, uuid, text) from public;
revoke execute on function public.admin_definir_agiota(uuid, boolean) from public;
grant execute on function
  public.admin_redefinir_senha(uuid, uuid, text),
  public.admin_definir_agiota(uuid, boolean)
to anon, authenticated;

notify pgrst, 'reload schema';
