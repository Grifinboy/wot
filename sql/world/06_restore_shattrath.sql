SET NAMES utf8mb4;
-- Вернуть NPC и объекты Шаттрата из бэкапа (после 05_empty_shattrath.sql). Затем перезапустить worldserver.
SET @cx = -1830, @cy = 5420, @r = 470;
INSERT IGNORE INTO `creature`   SELECT * FROM `chronicle_backup_creature`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r;
INSERT IGNORE INTO `gameobject` SELECT * FROM `chronicle_backup_gameobject`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r;
