-- Apply to acore_characters. Repeatable, does not modify existing game data.
CREATE TABLE IF NOT EXISTS chronicle_ai_memory (
    npc_key VARCHAR(120) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    player_guid INT UNSIGNED NOT NULL,
    history_json MEDIUMTEXT NOT NULL,
    exchanges INT UNSIGNED NOT NULL DEFAULT 0,
    last_seen TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (npc_key, player_guid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
