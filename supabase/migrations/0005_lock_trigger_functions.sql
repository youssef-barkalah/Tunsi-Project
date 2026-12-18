-- =============================================================================
-- Tunsi Project - 0005_lock_trigger_functions.sql
-- Found by Supabase's security advisor on the live project: functions created
-- after 0002 inherited Supabase's default EXECUTE grants, so the trigger-only
-- SECURITY DEFINER function log_revision() was callable through /rest/v1/rpc.
--
-- Trigger functions never need EXECUTE for the API roles (the privilege is
-- checked when the trigger is created, not when it fires).
--
-- Deliberately NOT revoked: is_admin, entry_is_published, source_is_published,
-- research_note_is_public (RLS policies call them as the querying role),
-- is_importing (called by invoker-rights triggers), search_entries (public
-- search), and the three admin_* functions (gated by is_admin() inside).
-- =============================================================================

revoke all on function public.log_revision()                       from public, anon, authenticated;
revoke all on function public.set_updated_at()                     from public, anon, authenticated;
revoke all on function public.entries_manage_published_at()        from public, anon, authenticated;
revoke all on function public.validate_claim_target()              from public, anon, authenticated;
revoke all on function public.entries_require_source_for_verified() from public, anon, authenticated;
