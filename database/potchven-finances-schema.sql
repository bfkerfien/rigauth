-- Potchven Finance schema; isolated from all non-finance SeAT tables.
CREATE TABLE fin_owners (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, eve_id BIGINT UNSIGNED NOT NULL,
 owner_type VARCHAR(24) NOT NULL, display_name VARCHAR(191) NOT NULL,
 is_active TINYINT(1) NOT NULL DEFAULT 1,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), UNIQUE KEY fin_owner_eve_unique(owner_type,eve_id), KEY fin_owner_active_idx(is_active,owner_type)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_oauth_credentials (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, owner_id BIGINT UNSIGNED NOT NULL,
 access_token_ciphertext LONGTEXT NULL, refresh_token_ciphertext LONGTEXT NOT NULL,
 access_token_expires_at DATETIME NULL, scopes TEXT NULL, revoked_at DATETIME NULL,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), UNIQUE KEY fin_oauth_owner_unique(owner_id),
 CONSTRAINT fin_oauth_owner_fk FOREIGN KEY(owner_id) REFERENCES fin_owners(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_wallet_snapshots (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, owner_id BIGINT UNSIGNED NOT NULL,
 balance_isk DECIMAL(24,2) NOT NULL DEFAULT 0, captured_at DATETIME NOT NULL,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(id),
 KEY fin_wallet_snapshot_idx(owner_id,captured_at),
 CONSTRAINT fin_wallet_snapshot_owner_fk FOREIGN KEY(owner_id) REFERENCES fin_owners(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_wallet_entries (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, owner_id BIGINT UNSIGNED NOT NULL,
 source_type VARCHAR(64) NOT NULL DEFAULT 'journal', external_id VARCHAR(100) NOT NULL,
 occurred_at DATETIME NOT NULL, reference_type VARCHAR(100) NULL,
 amount_isk DECIMAL(24,2) NOT NULL DEFAULT 0, description TEXT NULL,
 is_operational_expense TINYINT(1) NOT NULL DEFAULT 0, expense_category VARCHAR(100) NULL,
 raw_payload LONGTEXT NULL, created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), UNIQUE KEY fin_wallet_external_unique(owner_id,source_type,external_id),
 KEY fin_wallet_time_idx(occurred_at), KEY fin_wallet_source_ref_idx(source_type,reference_type),
 KEY fin_wallet_owner_time_idx(owner_id,occurred_at),
 CONSTRAINT fin_wallet_owner_fk FOREIGN KEY(owner_id) REFERENCES fin_owners(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_asset_snapshots (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, owner_id BIGINT UNSIGNED NOT NULL,
 captured_at DATETIME NOT NULL, pricing_source VARCHAR(64) NOT NULL DEFAULT 'not_priced',
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(id), KEY fin_asset_snapshot_idx(owner_id,captured_at),
 CONSTRAINT fin_asset_snapshot_owner_fk FOREIGN KEY(owner_id) REFERENCES fin_owners(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_asset_items (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, snapshot_id BIGINT UNSIGNED NOT NULL,
 item_type_id BIGINT UNSIGNED NOT NULL, quantity BIGINT NOT NULL DEFAULT 0,
 location_id BIGINT UNSIGNED NULL, raw_payload LONGTEXT NULL,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(id),
 KEY fin_asset_items_snapshot_idx(snapshot_id), KEY fin_asset_items_type_idx(item_type_id),
 CONSTRAINT fin_asset_items_snapshot_fk FOREIGN KEY(snapshot_id) REFERENCES fin_asset_snapshots(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_sync_state (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, owner_id BIGINT UNSIGNED NOT NULL,
 resource_key VARCHAR(100) NOT NULL, last_success_at DATETIME NULL, last_error TEXT NULL,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), KEY fin_sync_owner_resource_idx(owner_id,resource_key), KEY fin_sync_success_idx(last_success_at),
 CONSTRAINT fin_sync_owner_fk FOREIGN KEY(owner_id) REFERENCES fin_owners(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_app_settings (
 setting_key VARCHAR(100) NOT NULL, setting_value VARCHAR(255) NOT NULL,
 updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(setting_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_site_events (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, occurred_at DATETIME NOT NULL,
 status VARCHAR(32) NOT NULL DEFAULT 'needs_review', payout_count INT UNSIGNED NOT NULL DEFAULT 0,
 total_payout_isk DECIMAL(24,2) NOT NULL DEFAULT 0, revenue_credit_isk DECIMAL(24,2) NOT NULL DEFAULT 0,
 source VARCHAR(24) NOT NULL DEFAULT 'manual', review_note TEXT NULL,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), KEY fin_site_event_time_idx(occurred_at), KEY fin_site_event_source_idx(source,status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_site_payouts (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, site_event_id BIGINT UNSIGNED NOT NULL,
 wallet_entry_id BIGINT UNSIGNED NOT NULL, payout_amount_isk DECIMAL(24,2) NOT NULL DEFAULT 0,
 created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(id),
 UNIQUE KEY fin_site_payout_wallet_unique(wallet_entry_id), KEY fin_site_payout_event_idx(site_event_id),
 CONSTRAINT fin_site_payout_event_fk FOREIGN KEY(site_event_id) REFERENCES fin_site_events(id) ON DELETE CASCADE,
 CONSTRAINT fin_site_payout_wallet_fk FOREIGN KEY(wallet_entry_id) REFERENCES fin_wallet_entries(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_srp_obligations (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, site_event_id BIGINT UNSIGNED NOT NULL,
 amount_isk DECIMAL(24,2) NOT NULL DEFAULT 0, status VARCHAR(32) NOT NULL DEFAULT 'pending_transfer',
 note TEXT NULL, created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), KEY fin_srp_status_idx(status), KEY fin_srp_event_idx(site_event_id),
 CONSTRAINT fin_srp_event_fk FOREIGN KEY(site_event_id) REFERENCES fin_site_events(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE fin_isk_hour_sessions (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, started_at DATETIME NOT NULL, stopped_at DATETIME NULL,
 telemetry_units BIGINT UNSIGNED NOT NULL DEFAULT 0, corp_ticks_count INT UNSIGNED NOT NULL DEFAULT 0,
 corp_ticks_isk DECIMAL(20,2) NOT NULL DEFAULT 0, telemetry_value_isk DECIMAL(20,2) NOT NULL DEFAULT 0,
 srp_expenses_isk DECIMAL(20,2) NOT NULL DEFAULT 0, character_expenses_isk DECIMAL(20,2) NOT NULL DEFAULT 0,
 net_isk DECIMAL(22,2) NOT NULL DEFAULT 0, duration_seconds INT UNSIGNED NOT NULL DEFAULT 0,
 isk_per_hour DECIMAL(24,2) NOT NULL DEFAULT 0, created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 PRIMARY KEY(id), KEY fin_isk_hour_sessions_period_idx(started_at,stopped_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
