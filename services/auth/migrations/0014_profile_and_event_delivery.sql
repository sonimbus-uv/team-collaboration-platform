ALTER TABLE auth.session_revocation_outbox
    ADD COLUMN published_at TIMESTAMPTZ,
    ADD COLUMN next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    ADD COLUMN delivery_attempt UUID;

CREATE INDEX session_revocation_pending_idx
    ON auth.session_revocation_outbox (next_attempt_at, occurred_at)
    WHERE published_at IS NULL;

CREATE TABLE auth.profiles (
    account_id UUID PRIMARY KEY REFERENCES auth.accounts(id) ON DELETE CASCADE,
    display_name TEXT NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 100),
    avatar_id TEXT CHECK (avatar_id IN ('sun', 'mountain', 'wave', 'leaf', 'moon', 'star')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1)
);

CREATE TABLE auth.profile_outbox (
    event_id UUID PRIMARY KEY,
    occurred_at TIMESTAMPTZ NOT NULL,
    event JSONB NOT NULL,
    published_at TIMESTAMPTZ,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    delivery_attempt UUID
);

CREATE INDEX profile_outbox_pending_idx ON auth.profile_outbox (next_attempt_at, occurred_at)
    WHERE published_at IS NULL;

CREATE FUNCTION auth.record_profile_update() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    id UUID := gen_random_uuid();
    instant TIMESTAMPTZ := clock_timestamp();
    account_status TEXT;
BEGIN
    SELECT CASE WHEN status = 'locked' THEN 'suspended' ELSE status END
      INTO STRICT account_status FROM auth.accounts WHERE auth.accounts.id = NEW.account_id;

    INSERT INTO auth.profile_outbox(event_id, occurred_at, event)
    VALUES (id, instant, jsonb_build_object(
        'type', 'user.updated', 'version', 1, 'event_id', id, 'occurred_at', instant,
        'correlation_id', NULL,
        'payload', jsonb_build_object('user_id', NEW.account_id,
            'display_name', NEW.display_name, 'avatar_id', NEW.avatar_id,
            'account_status', account_status, 'version', NEW.version)));
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_profile_outbox AFTER INSERT OR UPDATE ON auth.profiles
FOR EACH ROW EXECUTE FUNCTION auth.record_profile_update();

CREATE FUNCTION auth.bump_profile_status_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE auth.profiles SET version = version + 1 WHERE account_id = NEW.id;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_account_status_profile AFTER UPDATE OF status ON auth.accounts
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION auth.bump_profile_status_version();
