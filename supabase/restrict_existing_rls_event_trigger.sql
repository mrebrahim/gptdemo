-- The project had an event-trigger function with default PUBLIC EXECUTE.
-- Event triggers do not need client EXECUTE privileges.
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
