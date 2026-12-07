-- Tend sync schema.
--
-- The app is local-first: these tables are a per-user backup that devices sync through.
-- Rules enforced here, not in the app:
--   * Row Level Security: a user only ever sees and writes their own rows.
--   * Last writer wins: an update with an older updated_at than the stored row is ignored, so a
--     slow or offline device can never overwrite a newer edit.
--   * server_updated_at is the server's own change clock. Devices pull "everything changed after
--     my cursor" by it, so a device with a wrong clock can never skip rows.
--   * Rows are never hard-deleted by clients. Deletions are tombstones (deleted_at) so they sync.

create table public.habits (
    id uuid primary key,
    user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
    name text not null check (char_length(name) between 1 and 80),
    symbol text not null check (char_length(symbol) between 1 and 64),
    color text not null check (char_length(color) between 1 and 32),
    schedule jsonb not null,
    kind jsonb not null,
    reminder_hour smallint check (reminder_hour between 0 and 23),
    reminder_minute smallint check (reminder_minute between 0 and 59),
    sort_order integer not null default 0,
    start_day date not null,
    is_archived boolean not null default false,
    updated_at timestamptz not null,
    deleted_at timestamptz,
    server_updated_at timestamptz not null default clock_timestamp()
);

create index habits_user_changes on public.habits (user_id, server_updated_at);

create table public.check_ins (
    habit_id uuid not null references public.habits (id) on delete cascade,
    day date not null,
    user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
    value double precision not null check (value >= 0 and value < 10000000),
    updated_at timestamptz not null,
    deleted_at timestamptz,
    server_updated_at timestamptz not null default clock_timestamp(),
    primary key (habit_id, day)
);

create index check_ins_user_changes on public.check_ins (user_id, server_updated_at);

-- Last writer wins, owner is fixed, and every accepted write gets a fresh server timestamp.
-- clock_timestamp() (not now()) so rows written in one batch still get distinct, increasing values
-- and a page boundary can never fall between two rows with the same cursor.
create function public.accept_latest_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_op = 'UPDATE' then
        if new.updated_at < old.updated_at then
            return null; -- an older write: keep the stored row untouched
        end if;
        new.user_id := old.user_id;
    end if;
    new.server_updated_at := clock_timestamp();
    return new;
end;
$$;

create trigger habits_accept_latest_write
    before insert or update on public.habits
    for each row execute function public.accept_latest_write();

create trigger check_ins_accept_latest_write
    before insert or update on public.check_ins
    for each row execute function public.accept_latest_write();

-- Row Level Security.
alter table public.habits enable row level security;
alter table public.check_ins enable row level security;

create policy "Owners read their habits" on public.habits
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "Owners add habits" on public.habits
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Owners change their habits" on public.habits
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Owners read their check-ins" on public.check_ins
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "Owners add check-ins to their habits" on public.check_ins
    for insert to authenticated with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.habits h where h.id = habit_id and h.user_id = (select auth.uid()))
    );
create policy "Owners change their check-ins" on public.check_ins
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Supabase grants everything on new public tables by default. Narrow it: signed-out users get
-- nothing, signed-in users can read, add and change (never hard-delete) their own rows.
revoke all on public.habits, public.check_ins from anon, authenticated;
grant select, insert, update on public.habits, public.check_ins to authenticated;

-- Account deletion, required by App Store guideline 5.1.1(v). Removing the auth user cascades to
-- every habit and check-in. Runs as the function owner because users cannot touch auth.users.
create function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if me is null then
        raise exception 'Not signed in' using errcode = '42501';
    end if;
    delete from auth.users where id = me;
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke execute on function public.accept_latest_write() from public, anon, authenticated;
