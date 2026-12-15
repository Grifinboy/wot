SET NAMES utf8mb4;
-- Вернуть Чёрные топи как были: NPC, объекты и условия входа (после 07 и 08). Затем перезапустить worldserver.
INSERT IGNORE INTO `creature`   SELECT * FROM `chronicle_backup_creature`   WHERE `map` = 269;
INSERT IGNORE INTO `gameobject` SELECT * FROM `chronicle_backup_gameobject` WHERE `map` = 269;
INSERT IGNORE INTO `dungeon_access_requirements`
SELECT b.* FROM `chronicle_backup_access` b
JOIN `dungeon_access_template` t ON t.`id` = b.`dungeon_access_id`
WHERE t.`map_id` = 269 AND t.`difficulty` = 0;
UPDATE `dungeon_access_template` SET `min_level` = 66 WHERE `map_id` = 269 AND `difficulty` = 0;
