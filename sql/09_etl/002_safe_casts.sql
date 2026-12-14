-- 002_safe_casts.sql
-- Day 21: Safe casting helpers returning NULL instead of raising exceptions on dirty input.

CREATE OR REPLACE FUNCTION staging.try_numeric(t TEXT)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
  RETURN replace(
    regexp_replace(btrim(t), '^(' || U&'\20B9' || '|rs\.?|inr)\s*', '', 'i'),
    ',',
    ''
  )::numeric;
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;

COMMENT ON FUNCTION staging.try_numeric(TEXT) IS 'Strips INR currency prefixes/commas and safely casts to NUMERIC, returning NULL on invalid input.';

-- Assumes DD/MM/YYYY for slash-separated dates; YYYY-MM-DD for ISO dates.
-- Uses make_date() to reject impossible calendar dates like 31/02/2026.
CREATE OR REPLACE FUNCTION staging.try_date(t TEXT)
RETURNS DATE
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
  IF btrim(t) ~ '^\d{4}-\d{2}-\d{2}$' THEN
    RETURN btrim(t)::date;
  ELSIF btrim(t) ~ '^\d{2}/\d{2}/\d{4}$' THEN
    RETURN make_date(
      split_part(btrim(t), '/', 3)::int,
      split_part(btrim(t), '/', 2)::int,
      split_part(btrim(t), '/', 1)::int
    );
  END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;

COMMENT ON FUNCTION staging.try_date(TEXT) IS 'Regex-gated date parser accepting ISO YYYY-MM-DD or DD/MM/YYYY; returns NULL on invalid dates.';
