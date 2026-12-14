SET NAMES utf8mb4;
-- Запас NPC-шаблонов для переименования в билдере (9101001–9101300).
-- Сервер загружает шаблоны только при старте, а `.reload creature_template` обновляет лишь уже загруженные,
-- поэтому заводим «пустые» шаблоны заранее. Билдер берёт свободный, пишет в него имя и перезагружает.
-- Применить к acore_world, затем перезапустить worldserver. Повторный запуск безопасен (добавит недостающие).

CREATE TABLE IF NOT EXISTS `chronicle_npc_slot` (
  `entry`    INT UNSIGNED NOT NULL,
  `name`     VARCHAR(100) NOT NULL,
  `subname`  VARCHAR(100) NOT NULL DEFAULT '',
  `taken_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`entry`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='Занятые билдером шаблоны NPC';

DROP PROCEDURE IF EXISTS `chronicle_make_slots`;
DELIMITER //
CREATE PROCEDURE `chronicle_make_slots`(IN base_entry INT UNSIGNED, IN first_entry INT UNSIGNED, IN cnt INT)
BEGIN
  DECLARE i INT DEFAULT 0;
  DROP TEMPORARY TABLE IF EXISTS `tmp_slot`;
  CREATE TEMPORARY TABLE `tmp_slot` LIKE `creature_template`;
  WHILE i < cnt DO
    IF NOT EXISTS (SELECT 1 FROM `creature_template` WHERE `entry` = first_entry + i) THEN
      DELETE FROM `tmp_slot`;
      INSERT INTO `tmp_slot` SELECT * FROM `creature_template` WHERE `entry` = base_entry;
      UPDATE `tmp_slot` SET `entry` = first_entry + i, `name` = CONCAT('NPC ', first_entry + i), `subname` = '',
        `AIName` = '', `ScriptName` = '', `faction` = 35, `npcflag` = 0, `gossip_menu_id` = 0, `unit_flags` = 2,
        `lootid` = 0, `mingold` = 0, `maxgold` = 0, `VerifiedBuild` = 0;
      INSERT INTO `creature_template` SELECT * FROM `tmp_slot`;
      INSERT IGNORE INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`)
        VALUES (first_entry + i, 0, 2123, 1, 1, 0);
    END IF;
    SET i = i + 1;
  END WHILE;
  DROP TEMPORARY TABLE `tmp_slot`;
END //
DELIMITER ;

-- Основа: тауренский шаман-наставник 3030 (гуманоид, дружелюбный); облик билдер задаёт на лету.
CALL `chronicle_make_slots`(3030, 9101001, 300);
DROP PROCEDURE `chronicle_make_slots`;
