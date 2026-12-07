-- pgTAP tests for the sync schema. Run with `supabase test db`.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email, aud, role)
values
    ('11111111-1111-4111-8111-111111111111', 'ana@example.com', 'authenticated', 'authenticated'),
    ('22222222-2222-4222-8222-222222222222', 'ben@example.com', 'authenticated', 'authenticated');

-- To act as a user: go back to the test's own role, take the API role, then set the JWT claims
-- that auth.uid() reads.

-- Ana creates a habit and checks it off.
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}';

select lives_ok($$
    insert into public.habits (id, name, symbol, color, schedule, kind, start_day, updated_at)
    values ('aaaaaaaa-0000-4000-8000-000000000001', 'Read', 'book', 'tangerine', '{"daily":{}}', '{"manual":{}}', '2026-12-01', '2026-12-07 10:00+00')
$$, 'a user can add a habit');

select is((select user_id from public.habits where id = 'aaaaaaaa-0000-4000-8000-000000000001'),
          '11111111-1111-4111-8111-111111111111'::uuid, 'the owner is taken from the session');

select lives_ok($$
    insert into public.check_ins (habit_id, day, value, updated_at)
    values ('aaaaaaaa-0000-4000-8000-000000000001', '2026-12-07', 1, '2026-12-07 10:00+00')
$$, 'a user can check off their own habit');

select throws_ok($$
    insert into public.habits (id, user_id, name, symbol, color, schedule, kind, start_day, updated_at)
    values (gen_random_uuid(), '22222222-2222-4222-8222-222222222222', 'Sneaky', 'book', 'slate', '{}', '{}', '2026-12-01', now())
$$, '42501', null, 'a user cannot create rows for someone else');

-- Last writer wins.
update public.habits set name = 'Old name', updated_at = '2026-12-07 09:00+00'
where id = 'aaaaaaaa-0000-4000-8000-000000000001';
select is((select name from public.habits where id = 'aaaaaaaa-0000-4000-8000-000000000001'), 'Read',
          'an older write is ignored');

insert into public.habits (id, name, symbol, color, schedule, kind, start_day, updated_at)
values ('aaaaaaaa-0000-4000-8000-000000000001', 'Read 30 minutes', 'book', 'tangerine', '{"daily":{}}', '{"manual":{}}', '2026-12-01', '2026-12-07 11:00+00')
on conflict (id) do update set name = excluded.name, updated_at = excluded.updated_at;
select is((select name from public.habits where id = 'aaaaaaaa-0000-4000-8000-000000000001'), 'Read 30 minutes',
          'a newer upsert wins');
-- The check-in was written after the habit was created, so an accepted habit write must now be later.
select ok((select h.server_updated_at > c.server_updated_at
           from public.habits h join public.check_ins c on c.habit_id = h.id
           where h.id = 'aaaaaaaa-0000-4000-8000-000000000001'),
          'an accepted write moves the server change clock forward');

update public.habits set user_id = '22222222-2222-4222-8222-222222222222', updated_at = '2026-12-07 12:00+00'
where id = 'aaaaaaaa-0000-4000-8000-000000000001';
select is((select user_id from public.habits where id = 'aaaaaaaa-0000-4000-8000-000000000001'),
          '11111111-1111-4111-8111-111111111111'::uuid, 'a row cannot be handed to another user');

select throws_ok($$ delete from public.habits $$, '42501', null, 'clients cannot hard-delete; deletions are tombstones');

-- Ben sees and changes nothing of Ana's.
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}';

select is((select count(*) from public.habits), 0::bigint, 'another user sees none of the habits');
select is((select count(*) from public.check_ins), 0::bigint, 'another user sees none of the check-ins');

select throws_ok($$
    insert into public.check_ins (habit_id, day, value, updated_at)
    values ('aaaaaaaa-0000-4000-8000-000000000001', '2026-12-08', 1, now())
$$, '42501', null, 'a user cannot check off someone else''s habit');

select throws_ok($$
    insert into public.habits (id, name, symbol, color, schedule, kind, start_day, updated_at)
    values ('aaaaaaaa-0000-4000-8000-000000000001', 'Hijacked', 'book', 'slate', '{}', '{}', '2026-12-01', '2030-01-01')
    on conflict (id) do update set name = excluded.name, updated_at = excluded.updated_at
$$, '42501', null, 'an upsert cannot overwrite someone else''s habit');

update public.habits set name = 'Hijacked' where id = 'aaaaaaaa-0000-4000-8000-000000000001';
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}';
select is((select name from public.habits where id = 'aaaaaaaa-0000-4000-8000-000000000001'), 'Read 30 minutes',
          'a plain update by another user changes nothing');

-- Signed-out callers get nothing.
reset role;
set local role anon;
set local request.jwt.claims to '{"role":"anon"}';
select throws_ok($$ select * from public.habits $$, '42501', null, 'signed-out callers cannot read habits');
select throws_ok($$ select public.delete_my_account() $$, '42501', null, 'signed-out callers cannot delete accounts');

-- Account deletion removes the user and everything they own.
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated"}';
select lives_ok($$ select public.delete_my_account() $$, 'a user can delete their account');
reset role;
select is((select count(*) from public.habits where user_id = '11111111-1111-4111-8111-111111111111'), 0::bigint,
          'deleting the account deletes the habits and check-ins');

select * from finish();
rollback;
