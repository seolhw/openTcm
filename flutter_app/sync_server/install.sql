-- Run once, inside a transaction. A separate schema keeps Payload migrations isolated.
SET LOCAL lock_timeout = '5s';
CREATE SCHEMA open_tcm_sync;
CREATE TABLE open_tcm_sync.sync_versions (
  collection text PRIMARY KEY,
  epoch uuid NOT NULL DEFAULT gen_random_uuid(),
  version bigint NOT NULL DEFAULT 0,
  floor bigint NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO open_tcm_sync.sync_versions(collection) VALUES ('prescription'), ('tmc');
CREATE TABLE open_tcm_sync.sync_changes (
  collection text NOT NULL,
  version bigint NOT NULL,
  record_id integer NOT NULL,
  operation text NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(collection,version)
);
CREATE INDEX sync_expiry ON open_tcm_sync.sync_changes(changed_at);
CREATE FUNCTION open_tcm_sync.track() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE v bigint;
BEGIN
  -- The row lock lasts to commit. Rolled-back writes consume no versions.
  UPDATE open_tcm_sync.sync_versions
    SET version=version+1, updated_at=clock_timestamp()
    WHERE collection=TG_TABLE_NAME RETURNING version INTO STRICT v;
  IF TG_OP='TRUNCATE' OR (TG_OP='UPDATE' AND OLD.id IS DISTINCT FROM NEW.id) THEN
    UPDATE open_tcm_sync.sync_versions SET floor=v WHERE collection=TG_TABLE_NAME;
  ELSE
    INSERT INTO open_tcm_sync.sync_changes(collection,version,record_id,operation)
      VALUES (TG_TABLE_NAME,v,CASE WHEN TG_OP='DELETE' THEN OLD.id ELSE NEW.id END,TG_OP);
  END IF;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION open_tcm_sync.track() FROM PUBLIC;
CREATE TRIGGER open_tcm_track AFTER INSERT OR UPDATE OR DELETE ON public.prescription
 FOR EACH ROW EXECUTE FUNCTION open_tcm_sync.track();
CREATE TRIGGER open_tcm_track AFTER INSERT OR UPDATE OR DELETE ON public.tmc
 FOR EACH ROW EXECUTE FUNCTION open_tcm_sync.track();
CREATE TRIGGER open_tcm_reset AFTER TRUNCATE ON public.prescription
 FOR EACH STATEMENT EXECUTE FUNCTION open_tcm_sync.track();
CREATE TRIGGER open_tcm_reset AFTER TRUNCATE ON public.tmc
 FOR EACH STATEMENT EXECUTE FUNCTION open_tcm_sync.track();
