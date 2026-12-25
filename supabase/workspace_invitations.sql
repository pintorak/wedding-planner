-- Secure groom invitation flow for Wedding Planner
-- Run this script in Supabase SQL Editor after confirming the existing workspace tables.

create extension if not exists pgcrypto;

create table if not exists public.workspace_invitations (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  invited_email text not null,
  token_hash text not null unique,
  invited_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '48 hours'),
  accepted_at timestamptz,
  accepted_by uuid references auth.users(id) on delete set null,
  revoked_at timestamptz
);

create index if not exists workspace_invitations_workspace_id_idx
  on public.workspace_invitations(workspace_id);
create index if not exists workspace_invitations_email_idx
  on public.workspace_invitations(lower(invited_email));

alter table public.workspace_invitations enable row level security;
revoke all on public.workspace_invitations from anon, authenticated;

create or replace function public.create_workspace_invitation(
  p_workspace_id uuid,
  p_invited_email text
)
returns table(invitation_token text, expires_at timestamptz, workspace_name text)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text := lower(trim(coalesce(p_invited_email, '')));
  v_token text;
  v_workspace_name text;
  v_member_count integer;
begin
  if v_user_id is null then
    raise exception 'กรุณาเข้าสู่ระบบก่อน';
  end if;
  if v_email = '' or position('@' in v_email) < 2 then
    raise exception 'กรุณากรอกอีเมลเจ้าบ่าวให้ถูกต้อง';
  end if;
  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = p_workspace_id and wm.user_id = v_user_id
  ) then
    raise exception 'คุณไม่มีสิทธิ์เชิญสมาชิกใน Workspace นี้';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_workspace_id::text, 0));

  select count(*) into v_member_count
  from public.workspace_members wm
  where wm.workspace_id = p_workspace_id;

  if v_member_count >= 2 then
    raise exception 'Workspace นี้มีสมาชิกครบ 2 คนแล้ว';
  end if;

  if exists (
    select 1 from public.workspace_members wm
    join auth.users u on u.id = wm.user_id
    where wm.workspace_id = p_workspace_id and lower(u.email) = v_email
  ) then
    raise exception 'อีเมลนี้เป็นสมาชิกของ Workspace อยู่แล้ว';
  end if;

  update public.workspace_invitations
  set revoked_at = now()
  where workspace_id = p_workspace_id
    and accepted_at is null
    and revoked_at is null;

  select w.name into v_workspace_name
  from public.workspaces w where w.id = p_workspace_id;

  if v_workspace_name is null then
    raise exception 'ไม่พบ Workspace';
  end if;

  v_token := encode(gen_random_bytes(32), 'hex');

  insert into public.workspace_invitations (
    workspace_id, invited_email, token_hash, invited_by, expires_at
  ) values (
    p_workspace_id, v_email, encode(digest(v_token, 'sha256'), 'hex'),
    v_user_id, now() + interval '48 hours'
  );

  return query
  select v_token, now() + interval '48 hours', v_workspace_name;
end;
$$;

create or replace function public.accept_workspace_invitation(p_token text)
returns table(workspace_id uuid, workspace_name text)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  v_invitation public.workspace_invitations%rowtype;
  v_workspace_name text;
  v_member_count integer;
begin
  if v_user_id is null then
    raise exception 'กรุณาสมัครสมาชิกหรือเข้าสู่ระบบก่อน';
  end if;
  if coalesce(p_token, '') = '' then
    raise exception 'ลิงก์คำเชิญไม่ถูกต้อง';
  end if;

  select * into v_invitation
  from public.workspace_invitations wi
  where wi.token_hash = encode(digest(p_token, 'sha256'), 'hex')
  for update;

  if not found then
    raise exception 'ไม่พบคำเชิญนี้ หรือ ลิงก์ไม่ถูกต้อง';
  end if;
  if v_invitation.revoked_at is not null then
    raise exception 'คำเชิญนี้ถูกยกเลิกแล้ว';
  end if;
  if v_invitation.accepted_at is not null then
    raise exception 'ลิงก์นี้ถูกใช้งานแล้ว';
  end if;
  if v_invitation.expires_at <= now() then
    raise exception 'ลิงก์คำเชิญหมดอายุแล้ว กรุณาขอลิงก์ใหม่';
  end if;
  if v_email = '' or v_email <> lower(v_invitation.invited_email) then
    raise exception 'อีเมลที่เข้าสู่ระบบไม่ตรงกับอีเมลที่เจ้าสาวเชิญ';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_invitation.workspace_id::text, 0));

  if exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = v_invitation.workspace_id and wm.user_id = v_user_id
  ) then
    raise exception 'คุณเป็นสมาชิกของ Workspace นี้อยู่แล้ว';
  end if;

  select count(*) into v_member_count
  from public.workspace_members wm
  where wm.workspace_id = v_invitation.workspace_id;
  if v_member_count >= 2 then
    raise exception 'Workspace นี้มีสมาชิกครบ 2 คนแล้ว';
  end if;

  select w.name into v_workspace_name
  from public.workspaces w where w.id = v_invitation.workspace_id;

  insert into public.workspace_members (workspace_id, user_id, role)
  values (v_invitation.workspace_id, v_user_id, 'editor');

  update public.workspace_invitations
  set accepted_at = now(), accepted_by = v_user_id
  where id = v_invitation.id;

  return query select v_invitation.workspace_id, v_workspace_name;
end;
$$;

create or replace function public.revoke_workspace_invitation(p_workspace_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = p_workspace_id and wm.user_id = auth.uid()
  ) then
    raise exception 'คุณไม่มีสิทธิ์ยกเลิกคำเชิญนี้';
  end if;

  update public.workspace_invitations
  set revoked_at = now()
  where workspace_id = p_workspace_id
    and accepted_at is null
    and revoked_at is null;

  return true;
end;
$$;

revoke all on function public.create_workspace_invitation(uuid, text) from public;
revoke all on function public.accept_workspace_invitation(text) from public;
revoke all on function public.revoke_workspace_invitation(uuid) from public;
grant execute on function public.create_workspace_invitation(uuid, text) to authenticated;
grant execute on function public.accept_workspace_invitation(text) to authenticated;
grant execute on function public.revoke_workspace_invitation(uuid) to authenticated;
