create table if not exists public.after_wedding_checklist (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  title text not null,
  category text,
  description text,
  due_date date,
  is_completed boolean not null default false,
  completed_at timestamptz,
  notes text,
  assigned_to text check (assigned_to in ('groom','bride','together')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.after_wedding_checklist enable row level security;

-- All Workspace members can view checklist items.
drop policy if exists "Workspace members can view after wedding checklist" on public.after_wedding_checklist;
create policy "Workspace members can view after wedding checklist"
on public.after_wedding_checklist for select to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = after_wedding_checklist.workspace_id
    and wm.user_id = auth.uid()
));

-- Only owners/admins/editors can create, edit, or delete checklist items.
drop policy if exists "Workspace members can insert after wedding checklist" on public.after_wedding_checklist;
drop policy if exists "Workspace members can update after wedding checklist" on public.after_wedding_checklist;
drop policy if exists "Workspace members can delete after wedding checklist" on public.after_wedding_checklist;
drop policy if exists "Workspace editors can insert after wedding checklist" on public.after_wedding_checklist;
drop policy if exists "Workspace editors can update after wedding checklist" on public.after_wedding_checklist;
drop policy if exists "Workspace editors can delete after wedding checklist" on public.after_wedding_checklist;

create policy "Workspace editors can insert after wedding checklist"
on public.after_wedding_checklist for insert to authenticated
with check (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = after_wedding_checklist.workspace_id
    and wm.user_id = auth.uid()
    and wm.role in ('owner','admin','editor')
));

create policy "Workspace editors can update after wedding checklist"
on public.after_wedding_checklist for update to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = after_wedding_checklist.workspace_id
    and wm.user_id = auth.uid()
    and wm.role in ('owner','admin','editor')
))
with check (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = after_wedding_checklist.workspace_id
    and wm.user_id = auth.uid()
    and wm.role in ('owner','admin','editor')
));

create policy "Workspace editors can delete after wedding checklist"
on public.after_wedding_checklist for delete to authenticated
using (exists (
  select 1 from public.workspace_members wm
  where wm.workspace_id = after_wedding_checklist.workspace_id
    and wm.user_id = auth.uid()
    and wm.role in ('owner','admin','editor')
));

create index if not exists after_wedding_checklist_workspace_id_idx
on public.after_wedding_checklist(workspace_id);
