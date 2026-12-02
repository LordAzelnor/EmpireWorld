CREATE TABLE password_resets (
  address text PRIMARY KEY REFERENCES account_emails(address) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL,
  send_due timestamptz,
  attempts integer NOT NULL DEFAULT 0,
  token_hash bytea UNIQUE,
  expires_at timestamptz
);
