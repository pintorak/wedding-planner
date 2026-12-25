create table if not exists public.wedding_vendors (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  category text not null,
  vendor_name text not null,
  contact_name text,
  phone text,
  contact_channel text,
  quoted_price numeric(12,2),
  deposit_amount numeric(12,2),
  booking_status text not null default 'not_contacted'
    check (booking_status in ('not_contacted','contacted','booked')),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.wedding_vendors enable row level security;

drop policy if exists "Workspace members can view wedding vendors" on public.wedding_vendors;
create policy "Workspace members can view wedding vendors"
on public.wedding_vendors for select to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = wedding_vendors.workspace_id
    and wm.user_id = auth.uid()
));

drop policy if exists "Workspace members can insert wedding vendors" on public.wedding_vendors;
create policy "Workspace members can insert wedding vendors"
on public.wedding_vendors for insert to authenticated
with check (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = wedding_vendors.workspace_id
    and wm.user_id = auth.uid()
));

drop policy if exists "Workspace members can update wedding vendors" on public.wedding_vendors;
create policy "Workspace members can update wedding vendors"
on public.wedding_vendors for update to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = wedding_vendors.workspace_id
    and wm.user_id = auth.uid()
))
with check (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = wedding_vendors.workspace_id
    and wm.user_id = auth.uid()
));

drop policy if exists "Workspace members can delete wedding vendors" on public.wedding_vendors;
create policy "Workspace members can delete wedding vendors"
on public.wedding_vendors for delete to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = wedding_vendors.workspace_id
    and wm.user_id = auth.uid()
));

create index if not exists wedding_vendors_workspace_id_idx
on public.wedding_vendors(workspace_id);
