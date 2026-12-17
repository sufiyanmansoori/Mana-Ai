CREATE TABLE ai_library_files (
  id uuid PRIMARY KEY,
  owner_subject text NOT NULL,
  file_name text NOT NULL CHECK (char_length(file_name) BETWEEN 1 AND 255),
  mime_type text NOT NULL CHECK (char_length(mime_type) BETWEEN 1 AND 255),
  byte_size integer NOT NULL CHECK (byte_size > 0),
  storage_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX ai_library_files_owner_created_idx
  ON ai_library_files (owner_subject, created_at DESC, id);

CREATE TABLE gmail_oauth_states (
  state_hash text PRIMARY KEY CHECK (char_length(state_hash) = 64),
  owner_subject text NOT NULL,
  expires_at timestamptz NOT NULL
);

CREATE INDEX gmail_oauth_states_expiry_idx
  ON gmail_oauth_states (expires_at);

CREATE TABLE gmail_connections (
  owner_subject text PRIMARY KEY,
  email_address text NOT NULL,
  encrypted_tokens bytea NOT NULL,
  nonce bytea NOT NULL CHECK (octet_length(nonce) = 12),
  auth_tag bytea NOT NULL CHECK (octet_length(auth_tag) = 16),
  token_expires_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
