-- Apply to acore_characters. Repeatable, does not modify existing game data.
CREATE TABLE IF NOT EXISTS chronicle_ai_memory (
    npc_key VARCHAR(120) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    player_guid INT UNSIGNED NOT NULL,
    history_json MEDIUMTEXT NOT NULL,
    exchanges INT UNSIGNED NOT NULL DEFAULT 0,
    last_seen TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (npc_key, player_guid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Experience and learned commands; reapply this migration on existing servers.
CREATE TABLE IF NOT EXISTS chronicle_ai_place (
    npc_key VARCHAR(120) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    map_id INT UNSIGNED NOT NULL,
    zone_id INT UNSIGNED NOT NULL,
    area_id INT UNSIGNED NOT NULL,
    map_name VARCHAR(150) NOT NULL,
    zone_name VARCHAR(150) NOT NULL,
    area_name VARCHAR(150) NOT NULL,
    x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL,
    observations INT UNSIGNED NOT NULL DEFAULT 1,
    last_seen DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (npc_key,map_id,zone_id,area_id),
    KEY recent (npc_key,last_seen)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS chronicle_ai_command (
    npc_key VARCHAR(120) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    player_guid INT UNSIGNED NOT NULL,
    phrase VARBINARY(512) NOT NULL,
    action_json VARCHAR(512) NOT NULL,
    learned TINYINT UNSIGNED NOT NULL DEFAULT 0,
    uses INT UNSIGNED NOT NULL DEFAULT 0,
    last_used DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (npc_key,player_guid,phrase)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
