SET NAMES utf8mb4;
-- Хроники Азерота: схема мировой базы (acore_world)
-- MySQL 8.4. Главы хранятся как данные, движок читает их при создании инстанса.

-- Главы
CREATE TABLE IF NOT EXISTS `chronicle_chapter` (
  `id`            INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `code`          VARCHAR(64)  NOT NULL COMMENT 'уникальный код, напр. a1_shadows_over_morass',
  `faction`       ENUM('alliance','horde','both') NOT NULL,
  `act`           TINYINT UNSIGNED NOT NULL COMMENT '0 = пролог',
  `order_in_act`  TINYINT UNSIGNED NOT NULL,
  `title`         VARCHAR(128) NOT NULL,
  `briefing`      TEXT NULL COMMENT 'текст Летописца',
  `map_id`        SMALLINT UNSIGNED NOT NULL COMMENT 'карта-основа',
  `entry_x`       FLOAT NOT NULL,
  `entry_y`       FLOAT NOT NULL,
  `entry_z`       FLOAT NOT NULL,
  `entry_o`       FLOAT NOT NULL DEFAULT 0,
  `min_level`     TINYINT UNSIGNED NOT NULL,
  `max_level`     TINYINT UNSIGNED NOT NULL,
  `solo`          TINYINT(1) NOT NULL DEFAULT 0 COMMENT '1 = одиночная сцена (пролог)',
  `time_limit`    INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'секунды, 0 = без таймера',
  `knowledge`     DECIMAL(4,2) NOT NULL DEFAULT 1.50 COMMENT '% Знания истории за главу',
  `xp_reward`     INT UNSIGNED NOT NULL DEFAULT 0,
  `title_id`      SMALLINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'CharTitles, 0 = нет',
  `requires_chapter` INT UNSIGNED NULL COMMENT 'предыдущая глава',
  `status`        ENUM('draft','test','published') NOT NULL DEFAULT 'draft',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_code` (`code`),
  KEY `idx_map` (`map_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Этапы главы
CREATE TABLE IF NOT EXISTS `chronicle_stage` (
  `chapter_id`  INT UNSIGNED NOT NULL,
  `stage`       TINYINT UNSIGNED NOT NULL,
  `name`        VARCHAR(128) NOT NULL,
  `checkpoint_x` FLOAT NULL COMMENT 'куда возвращать группу при провале',
  `checkpoint_y` FLOAT NULL,
  `checkpoint_z` FLOAT NULL,
  `checkpoint_o` FLOAT NULL,
  PRIMARY KEY (`chapter_id`,`stage`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Объекты сцены (ставятся редактором)
CREATE TABLE IF NOT EXISTS `chronicle_object` (
  `id`          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `chapter_id`  INT UNSIGNED NOT NULL,
  `tag`         VARCHAR(64) NULL COMMENT 'метка для сценария, напр. brazier_1',
  `object_group` VARCHAR(64) NULL COMMENT 'группа, напр. rifts',
  `entry`       INT UNSIGNED NOT NULL COMMENT 'gameobject_template.entry',
  `x` FLOAT NOT NULL, `y` FLOAT NOT NULL, `z` FLOAT NOT NULL, `o` FLOAT NOT NULL,
  `rot0` FLOAT NOT NULL DEFAULT 0, `rot1` FLOAT NOT NULL DEFAULT 0,
  `rot2` FLOAT NOT NULL DEFAULT 0, `rot3` FLOAT NOT NULL DEFAULT 1,
  `spawn_stage` TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '0 = со старта главы',
  `initial_state` TINYINT UNSIGNED NOT NULL DEFAULT 1,
  PRIMARY KEY (`id`),
  KEY `idx_chapter` (`chapter_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Существа сцены: союзники, герои лора, статичные враги
CREATE TABLE IF NOT EXISTS `chronicle_creature` (
  `id`          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `chapter_id`  INT UNSIGNED NOT NULL,
  `tag`         VARCHAR(64) NULL COMMENT 'напр. delane, lothar',
  `creature_group` VARCHAR(64) NULL COMMENT 'напр. refugees',
  `entry`       INT UNSIGNED NOT NULL COMMENT 'creature_template.entry',
  `x` FLOAT NOT NULL, `y` FLOAT NOT NULL, `z` FLOAT NOT NULL, `o` FLOAT NOT NULL,
  `spawn_stage` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `role`        ENUM('ally','enemy','lore_hero','neutral') NOT NULL DEFAULT 'neutral',
  `invulnerable` TINYINT(1) NOT NULL DEFAULT 0,
  `must_survive` TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'гибель = провал этапа',
  PRIMARY KEY (`id`),
  KEY `idx_chapter` (`chapter_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Маршруты и точки
CREATE TABLE IF NOT EXISTS `chronicle_waypoint` (
  `chapter_id`  INT UNSIGNED NOT NULL,
  `path`        VARCHAR(64) NOT NULL COMMENT 'напр. south_road',
  `point`       SMALLINT UNSIGNED NOT NULL,
  `x` FLOAT NOT NULL, `y` FLOAT NOT NULL, `z` FLOAT NOT NULL,
  `wait_ms`     INT UNSIGNED NOT NULL DEFAULT 0,
  `run`         TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`chapter_id`,`path`,`point`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Зоны-триггеры (цилиндр: центр + радиус + высота)
CREATE TABLE IF NOT EXISTS `chronicle_zone` (
  `chapter_id`  INT UNSIGNED NOT NULL,
  `tag`         VARCHAR(64) NOT NULL,
  `x` FLOAT NOT NULL, `y` FLOAT NOT NULL, `z` FLOAT NOT NULL,
  `radius`      FLOAT NOT NULL DEFAULT 10,
  `height`      FLOAT NOT NULL DEFAULT 10,
  PRIMARY KEY (`chapter_id`,`tag`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Волны
CREATE TABLE IF NOT EXISTS `chronicle_wave` (
  `chapter_id`  INT UNSIGNED NOT NULL,
  `wave`        TINYINT UNSIGNED NOT NULL,
  `line`        TINYINT UNSIGNED NOT NULL COMMENT 'строка состава волны',
  `entry`       INT UNSIGNED NOT NULL COMMENT 'creature_template.entry',
  `count`       TINYINT UNSIGNED NOT NULL DEFAULT 1,
  `spawn_zone`  VARCHAR(64) NOT NULL COMMENT 'chronicle_zone.tag точки появления',
  `path`        VARCHAR(64) NULL COMMENT 'маршрут атаки',
  `delay_ms`    INT UNSIGNED NOT NULL DEFAULT 0,
  `is_commander` TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (`chapter_id`,`wave`,`line`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Сценарий: правила «когда → сделать»
CREATE TABLE IF NOT EXISTS `chronicle_script` (
  `id`          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `chapter_id`  INT UNSIGNED NOT NULL,
  `stage`       TINYINT UNSIGNED NOT NULL,
  `sort`        SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  `trigger_type` VARCHAR(32) NOT NULL COMMENT 'STAGE_START, ENTER_ZONE, TIMER, WAVE_CLEARED, ...',
  `trigger_param1` VARCHAR(64) NULL,
  `trigger_param2` VARCHAR(64) NULL,
  `action_type` VARCHAR(32) NOT NULL COMMENT 'SAY, START_WAVE, NEXT_STAGE, ...',
  `action_param1` VARCHAR(255) NULL,
  `action_param2` VARCHAR(255) NULL,
  `action_param3` VARCHAR(255) NULL,
  `delay_ms`    INT UNSIGNED NOT NULL DEFAULT 0,
  `once`        TINYINT(1) NOT NULL DEFAULT 1,
  `comment`     VARCHAR(255) NULL,
  PRIMARY KEY (`id`),
  KEY `idx_chapter_stage` (`chapter_id`,`stage`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Тексты (реплики, окна Системы, крупный текст), чтобы не держать их в сценарии
CREATE TABLE IF NOT EXISTS `chronicle_text` (
  `chapter_id`  INT UNSIGNED NOT NULL,
  `tag`         VARCHAR(64) NOT NULL,
  `faction`     ENUM('alliance','horde','both') NOT NULL DEFAULT 'both',
  `kind`        ENUM('say','yell','screen','system','system_glitch','whisper') NOT NULL,
  `text`        TEXT NOT NULL,
  PRIMARY KEY (`chapter_id`,`tag`,`faction`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Искажения
CREATE TABLE IF NOT EXISTS `chronicle_distortion` (
  `id`          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `chapter_id`  INT UNSIGNED NOT NULL,
  `name`        VARCHAR(128) NOT NULL,
  `fix_object_group` VARCHAR(64) NULL COMMENT 'группа объектов, которые надо закрыть',
  `knowledge`   DECIMAL(4,2) NOT NULL DEFAULT 1.50,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Записи Летописи (шаблоны)
CREATE TABLE IF NOT EXISTS `chronicle_journal_entry` (
  `id`          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `chapter_id`  INT UNSIGNED NULL,
  `faction`     ENUM('alliance','horde','both') NOT NULL DEFAULT 'both',
  `title`       VARCHAR(128) NOT NULL,
  `text`        TEXT NOT NULL,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
