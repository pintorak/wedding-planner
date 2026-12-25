-- ⚠️ ARCHIVED / LEGACY MIGRATION — DO NOT RUN ON THE CURRENT PRODUCTION PROJECT.
-- This file belongs to the previous workspace-first purchase flow.
-- The current production flow is purchase-first: purchase_orders.workspace_id is NULL
-- until admin approval creates the Workspace and lifetime license.
-- The current RPCs/signatures and RLS policies differ from this legacy script.
-- Running this file may recreate obsolete functions/policies and weaken or break
-- the tested purchase flow. Keep this file for historical reference only.
-- For current production changes, create a new, reviewed migration based on the
-- live Supabase schema. Do not use this file to modify production.
--
-- Pinto Studio Wedding Planner: purchase and lifetime licensing foundation
-- Additive migration: does not alter or delete existing wedding data.
-- Run in Supabase SQL Editor after reviewing the notes below.
-- Existing workspaces are NOT automatically granted a license by this script.
-- The owner's development workspace will be grandfathered in a separate, explicit step.

create extension if not exists pgcrypto;

create table if not exists public.pinto_admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.purchase_orders (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  currency text not null default 'THB' check (currency = 'THB'),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected')),
  payment_proof_path text,
  customer_note text,
  admin_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null
);

create index if not exists purchase_orders_user_created_idx
  on public.purchase_orders(user_id, created_at desc);
create index if not exists purchase_orders_status_created_idx
  on public.purchase_orders(status, created_at desc);
create index if not exists purchase_orders_workspace_idx
  on public.purchase_orders(workspace_id);

create table if not exists public.workspace_licenses (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null unique references public.workspaces(id) on delete restrict,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  grant_type text not null check (grant_type in ('purchase','legacy','manual')),
  purchase_order_id uuid unique references public.purchase_orders(id) on delete restrict,
  granted_at timestamptz not null default now(),
  granted_by uuid references auth.users(id) on delete set null,
  note text,
  constraint workspace_license_purchase_consistency check (
    (grant_type = 'purchase' and purchase_order_id is not null)
    or (grant_type in ('legacy','manual') and purchase_order_id is null)
  )
);

create index if not exists workspace_licenses_owner_idx
  on public.workspace_licenses(owner_user_id);

create or replace function public.is_pinto_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.pinto_admin_users a
    where a.user_id = auth.uid()
  );
$$;

revoke all on function public.is_pinto_admin() from public;
grant execute on function public.is_pinto_admin() to authenticated;

alter table public.pinto_admin_users enable row level security;
alter table public.purchase_orders enable row level security;
alter table public.workspace_licenses enable row level security;

drop policy if exists pinto_admin_users_read_self on public.pinto_admin_users;
create policy pinto_admin_users_read_self
on public.pinto_admin_users for select to authenticated
using (user_id = auth.uid());

drop policy if exists purchase_orders_read_owner_or_admin on public.purchase_orders;
create policy purchase_orders_read_owner_or_admin
on public.purchase_orders for select to authenticated
using (user_id = auth.uid() or public.is_pinto_admin());

drop policy if exists purchase_orders_create_for_owned_unlicensed_workspace on public.purchase_orders;
create policy purchase_orders_create_for_owned_unlicensed_workspace
on public.purchase_orders for insert to authenticated
with check (
  user_id = auth.uid()
  and status = 'pending'
  and payment_proof_path is null
  and exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = purchase_orders.workspace_id
      and wm.user_id = auth.uid()
      and wm.role in ('owner','admin')
  )
  and not exists (
    select 1 from public.workspace_licenses wl
    where wl.workspace_id = purchase_orders.workspace_id
  )
);

drop policy if exists workspace_licenses_read_member_or_admin on public.workspace_licenses;
create policy workspace_licenses_read_member_or_admin
on public.workspace_licenses for select to authenticated
using (
  public.is_pinto_admin()
  or exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = workspace_licenses.workspace_id
      and wm.user_id = auth.uid()
  )
);

create or replace function public.attach_purchase_proof(
  p_order_id uuid,
  p_storage_path text
)
returns boolean
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  v_order public.purchase_orders%rowtype;
begin
  if auth.uid() is null then
    raise exception 'กรุณาเข้าสู่ระบบก่อน';
  end if;

  select * into v_order
  from public.purchase_orders
  where id = p_order_id and user_id = auth.uid()
  for update;

  if not found or v_order.status <> 'pending' then
    raise exception 'ไม่พบคำสั่งซื้อที่รอชำระเงิน';
  end if;

  if p_storage_path is null
     or p_storage_path not like auth.uid()::text || '/' || p_order_id::text || '/%' then
    raise exception 'ตำแหน่งไฟล์หลักฐานไม่ถูกต้อง';
  end if;

  if not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'payment-proofs' and o.name = p_storage_path
  ) then
    raise exception 'ไม่พบไฟล์หลักฐานการชำระเงิน';
  end if;

  update public.purchase_orders
  set payment_proof_path = p_storage_path
  where id = p_order_id;

  return true;
end;
$$;

create or replace function public.approve_purchase_order(p_order_id uuid, p_admin_note text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.purchase_orders%rowtype;
begin
  if not public.is_pinto_admin() then
    raise exception 'คุณไม่มีสิทธิ์อนุมัติคำสั่งซื้อ';
  end if;

  select * into v_order
  from public.purchase_orders
  where id = p_order_id
  for update;

  if not found or v_order.status <> 'pending' or v_order.payment_proof_path is null then
    raise exception 'ไม่พบคำสั่งซื้อที่รอตรวจสอบพร้อมหลักฐานการชำระเงิน';
  end if;

  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = v_order.workspace_id
      and wm.user_id = v_order.user_id
      and wm.role in ('owner','admin')
  ) then
    raise exception 'เจ้าของคำสั่งซื้อไม่ได้เป็นผู้ดูแล Workspace นี้แล้ว';
  end if;

  insert into public.workspace_licenses (
    workspace_id, owner_user_id, grant_type, purchase_order_id, granted_by, note
  ) values (
    v_order.workspace_id, v_order.user_id, 'purchase', v_order.id, auth.uid(), p_admin_note
  );

  update public.purchase_orders
  set status = 'approved',
      admin_note = p_admin_note,
      reviewed_at = now(),
      reviewed_by = auth.uid()
  where id = p_order_id;

  return true;
end;
$$;

create or replace function public.reject_purchase_order(p_order_id uuid, p_admin_note text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_pinto_admin() then
    raise exception 'คุณไม่มีสิทธิ์ปฏิเสธคำสั่งซื้อ';
  end if;
  if nullif(trim(coalesce(p_admin_note, '')), '') is null then
    raise exception 'กรุณาระบุเหตุผลในการปฏิเสธ';
  end if;

  update public.purchase_orders
  set status = 'rejected',
      admin_note = p_admin_note,
      reviewed_at = now(),
      reviewed_by = auth.uid()
  where id = p_order_id and status = 'pending';

  if not found then
    raise exception 'ไม่พบคำสั่งซื้อที่รอตรวจสอบ';
  end if;
  return true;
end;
$$;

revoke all on function public.attach_purchase_proof(uuid, text) from public;
revoke all on function public.approve_purchase_order(uuid, text) from public;
revoke all on function public.reject_purchase_order(uuid, text) from public;
grant execute on function public.attach_purchase_proof(uuid, text) to authenticated;
grant execute on function public.approve_purchase_order(uuid, text) to authenticated;
grant execute on function public.reject_purchase_order(uuid, text) to authenticated;

-- Private bucket for payment slips. Proof files are not publicly accessible.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists payment_proofs_upload_own_pending_order on storage.objects;
create policy payment_proofs_upload_own_pending_order
on storage.objects for insert to authenticated
with check (
  bucket_id = 'payment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (
    select 1 from public.purchase_orders po
    where po.id::text = (storage.foldername(name))[2]
      and po.user_id = auth.uid()
      and po.status = 'pending'
      and po.payment_proof_path is null
  )
);

drop policy if exists payment_proofs_read_owner_or_admin on storage.objects;
create policy payment_proofs_read_owner_or_admin
on storage.objects for select to authenticated
using (
  bucket_id = 'payment-proofs'
  and (
    public.is_pinto_admin()
    or exists (
      select 1 from public.purchase_orders po
      where po.payment_proof_path = storage.objects.name
        and po.user_id = auth.uid()
    )
  )
);

-- No customer update/delete policies are provided for payment proofs or orders.
