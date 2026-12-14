SET NAMES utf8mb4;
-- Хроники Азерота: схема базы персонажей (acore_characters)
-- MySQL 8.4.

-- Прохождение глав
CREATE TABLE IF NOT EXISTS `chronicle_progress` (
  `guid`        INT UNSIGNED NOT NULL COMMENT 'characters.guid',
  `chapter_id`  INT UNSIGNED NOT NULL,
  `completed_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `times_completed` SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  PRIMARY KEY (`guid`,`chapter_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Открытые записи Летописи
CREATE TABLE IF NOT EXISTS `chronicle_journal` (
  `guid`        INT UNSIGNED NOT NULL,
  `entry_id`    INT UNSIGNED NOT NULL COMMENT 'chronicle_journal_entry.id',
  `unlocked_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`guid`,`entry_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Результат Искажений по игроку
CREATE TABLE IF NOT EXISTS `chronicle_distortion_result` (
  `guid`          INT UNSIGNED NOT NULL,
  `distortion_id` INT UNSIGNED NOT NULL,
  `fixed`         TINYINT(1) NOT NULL COMMENT '1 = исправлено, 0 = пропущено',
  `at`            DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`guid`,`distortion_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Статус персонажа: пролог, Знание истории (кэш), счётчик смертей для шуток Системы
CREATE TABLE IF NOT EXISTS `chronicle_character` (
  `guid`          INT UNSIGNED NOT NULL,
  `prologue_done` TINYINT(1) NOT NULL DEFAULT 0,
  `knowledge`     DECIMAL(5,2) NOT NULL DEFAULT 0,
  `deaths`        INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
