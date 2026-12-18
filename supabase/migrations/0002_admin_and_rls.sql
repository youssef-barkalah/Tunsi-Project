-- =============================================================================
-- Tunsi Project - 0002_admin_and_rls.sql
-- Security model: default-deny grants + Row Level Security on EVERY table.
--
--   anon / signed-in non-admin : read published content only
--   admin (one user)           : full control, enforced by is_admin() in policies
--
-- Nothing in the frontend is trusted. A signed-in user who is not the admin
-- has exactly the same rights as an anonymous visitor.
-- =============================================================================

-- ---------- Helper functions (SECURITY DEFINER, empty search_path) -----------

-- True only for the single admin account recorded in public.admin_user.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.admin_user
    where user_id = (select auth.uid())
  );
$$;

create or replace function public.entry_is_published(p_entry_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.entries where id = p_entry_id and status = 'published');
$$;

create or replace function public.source_is_published(p_source_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.sources where id = p_source_id and is_published);
$$;

create or replace function public.research_note_is_public(p_note_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.research_notes n
    where n.id = p_note_id and n.status = 'published' and n.visibility = 'public'
      and (n.entry_id is null or public.entry_is_published(n.entry_id))
  );
$$;

-- ---------- Default-deny grants ---------------------------------------------

revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;

-- Future objects created by the migration role are also denied by default.
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- RLS policies call these helpers, so the API roles need EXECUTE on them.
grant execute on function public.is_admin()                         to anon, authenticated;
grant execute on function public.entry_is_published(uuid)           to anon, authenticated;
grant execute on function public.source_is_published(uuid)          to anon, authenticated;
grant execute on function public.research_note_is_public(uuid)      to anon, authenticated;

-- Public read access (rows are further limited by RLS below).
grant select on
  public.entries, public.alternative_spellings, public.definitions, public.examples,
  public.translations, public.pronunciations, public.linguistic_origins,
  public.regional_variations, public.related_words, public.entry_source_claims,
  public.orthography_letters, public.orthography_rules, public.research_notes,
  public.research_note_sources
  to anon, authenticated;

-- Sources are public (published rows only). Private notes live in source_private_notes.
grant select on public.sources to anon, authenticated;

-- Admin write access. Granted to the `authenticated` role, but every policy
-- below requires is_admin(), so a non-admin login still cannot write.
grant insert, update, delete on
  public.entries, public.alternative_spellings, public.definitions, public.examples,
  public.translations, public.pronunciations, public.linguistic_origins,
  public.regional_variations, public.related_words, public.sources,
  public.entry_source_claims, public.orthography_letters, public.orthography_rules,
  public.research_notes, public.research_note_sources, public.source_private_notes
  to authenticated;
grant select on public.source_private_notes to authenticated;

-- revision_history: admin can read; nobody can write through the API (triggers only).
grant select on public.revision_history to authenticated;

-- admin_user: no grants at all. Only is_admin() (definer) can read it.

-- ---------- Enable RLS on every table ---------------------------------------

alter table public.entries               enable row level security;
alter table public.alternative_spellings enable row level security;
alter table public.definitions           enable row level security;
alter table public.examples              enable row level security;
alter table public.translations          enable row level security;
alter table public.pronunciations        enable row level security;
alter table public.linguistic_origins    enable row level security;
alter table public.regional_variations   enable row level security;
alter table public.related_words         enable row level security;
alter table public.sources               enable row level security;
alter table public.entry_source_claims   enable row level security;
alter table public.orthography_letters   enable row level security;
alter table public.orthography_rules     enable row level security;
alter table public.research_notes        enable row level security;
alter table public.research_note_sources enable row level security;
alter table public.source_private_notes  enable row level security;
alter table public.revision_history     enable row level security;
alter table public.admin_user            enable row level security;
-- Force RLS so even the table owner path used by non-superuser owners is checked.
alter table public.admin_user            force row level security;

-- ---------- Admin: full access policies -------------------------------------

do $$
declare t text;
begin
  foreach t in array array[
    'entries','alternative_spellings','definitions','examples','translations',
    'pronunciations','linguistic_origins','regional_variations','related_words',
    'sources','entry_source_claims','orthography_letters','orthography_rules',
    'research_notes','research_note_sources','source_private_notes'
  ] loop
    execute format(
      'create policy %I on public.%I for all to authenticated
         using ((select public.is_admin())) with check ((select public.is_admin()))',
      t || '_admin_all', t);
  end loop;
end $$;

-- revision_history: admin read only. No insert/update/delete policy exists,
-- so the API can never alter history.
create policy revision_history_admin_read on public.revision_history
  for select to authenticated using ((select public.is_admin()));

-- admin_user: intentionally NO policies => no API access for any role.

-- ---------- Public read policies (published content only) -------------------

create policy entries_public_read on public.entries
  for select to anon, authenticated using (status = 'published');

create policy alt_spellings_public_read on public.alternative_spellings
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy definitions_public_read on public.definitions
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy examples_public_read on public.examples
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy translations_public_read on public.translations
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy pronunciations_public_read on public.pronunciations
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy origins_public_read on public.linguistic_origins
  for select to anon, authenticated using (public.entry_is_published(entry_id));

create policy regional_public_read on public.regional_variations
  for select to anon, authenticated using (public.entry_is_published(entry_id));

-- A relation is public only when BOTH words are published.
create policy related_public_read on public.related_words
  for select to anon, authenticated
  using (public.entry_is_published(entry_id) and public.entry_is_published(related_entry_id));

create policy sources_public_read on public.sources
  for select to anon, authenticated using (is_published);

-- A claim link is public only when its entry AND its source are published.
create policy claims_public_read on public.entry_source_claims
  for select to anon, authenticated
  using (public.entry_is_published(entry_id) and public.source_is_published(source_id));

create policy orthography_letters_public_read on public.orthography_letters
  for select to anon, authenticated using (status = 'published');

create policy orthography_rules_public_read on public.orthography_rules
  for select to anon, authenticated using (status = 'published');

create policy research_notes_public_read on public.research_notes
  for select to anon, authenticated
  using (status = 'published' and visibility = 'public'
         and (entry_id is null or public.entry_is_published(entry_id)));

create policy research_note_sources_public_read on public.research_note_sources
  for select to anon, authenticated
  using (public.research_note_is_public(research_note_id) and public.source_is_published(source_id));
