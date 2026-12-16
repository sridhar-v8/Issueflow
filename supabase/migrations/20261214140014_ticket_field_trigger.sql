-- Phase 3B: field-edit history. Runs as the function owner so authenticated
-- users do not need INSERT on the history table.

CREATE OR REPLACE FUNCTION public.record_ticket_field_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
BEGIN
  v_actor := auth.uid();
  IF v_actor IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.issue_summary IS DISTINCT FROM OLD.issue_summary THEN
    INSERT INTO public.ticket_field_change_events (
      ticket_id, actor_id, field_name, old_value, new_value
    )
    VALUES (OLD.id, v_actor, 'issue_summary', OLD.issue_summary, NEW.issue_summary);
  END IF;

  IF NEW.description IS DISTINCT FROM OLD.description THEN
    INSERT INTO public.ticket_field_change_events (
      ticket_id, actor_id, field_name, old_value, new_value
    )
    VALUES (OLD.id, v_actor, 'description', OLD.description, NEW.description);
  END IF;

  IF NEW.client_id IS DISTINCT FROM OLD.client_id THEN
    INSERT INTO public.ticket_field_change_events (
      ticket_id, actor_id, field_name, old_value, new_value
    )
    VALUES (OLD.id, v_actor, 'client_id', OLD.client_id::text, NEW.client_id::text);
  END IF;

  IF NEW.service_id IS DISTINCT FROM OLD.service_id THEN
    INSERT INTO public.ticket_field_change_events (
      ticket_id, actor_id, field_name, old_value, new_value
    )
    VALUES (OLD.id, v_actor, 'service_id', OLD.service_id::text, NEW.service_id::text);
  END IF;

  IF NEW.severity_id IS DISTINCT FROM OLD.severity_id THEN
    INSERT INTO public.ticket_field_change_events (
      ticket_id, actor_id, field_name, old_value, new_value
    )
    VALUES (OLD.id, v_actor, 'severity_id', OLD.severity_id::text, NEW.severity_id::text);
  END IF;

  NEW.updated_at := pg_catalog.now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.record_ticket_field_changes() FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS tickets_record_field_changes ON public.tickets;

CREATE TRIGGER tickets_record_field_changes
BEFORE UPDATE OF issue_summary, description, client_id, service_id, severity_id
ON public.tickets
FOR EACH ROW
EXECUTE FUNCTION public.record_ticket_field_changes();
