SET NAMES utf8mb4;
-- Вернуть Кузню Душ (карта 632) в исходный вид после первой версии пролога.
-- Нужно только тем, кто применял старый файл 02_prologue_forge_of_souls.sql.
-- Применить к acore_world, затем перезапустить worldserver.

INSERT IGNORE INTO `creature`   SELECT * FROM `chronicle_backup_creature`   WHERE `map` = 632;
INSERT IGNORE INTO `gameobject` SELECT * FROM `chronicle_backup_gameobject` WHERE `map` = 632;

UPDATE `instance_template` SET `script` = 'instance_forge_of_souls' WHERE `map` = 632;

UPDATE `dungeon_access_template`
SET `min_level` = 75, `max_level` = 0, `min_avg_item_level` = 180
WHERE `map_id` = 632 AND `difficulty` = 0;
