SET NAMES utf8mb4;
-- Пустые Чёрные топи (карта 269): убрать всех NPC и объекты инстанса, включая Медива и его событие.
-- Сюда редактором ставится содержание главы 1. Бэкап — в chronicle_backup_creature / chronicle_backup_gameobject,
-- возврат: 09_restore_black_morass.sql. Применить к acore_world, затем перезапустить worldserver.
CREATE TABLE IF NOT EXISTS `chronicle_backup_creature`   LIKE `creature`;
CREATE TABLE IF NOT EXISTS `chronicle_backup_gameobject` LIKE `gameobject`;

INSERT IGNORE INTO `chronicle_backup_creature`   SELECT * FROM `creature`   WHERE `map` = 269;
INSERT IGNORE INTO `chronicle_backup_gameobject` SELECT * FROM `gameobject` WHERE `map` = 269;

DELETE FROM `creature`   WHERE `map` = 269 AND `id` < 9100000;
DELETE FROM `gameobject` WHERE `map` = 269 AND `id` < 9100000;
