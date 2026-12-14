SET NAMES utf8mb4;
-- Пустой Шаттрат: убрать всех NPC и объекты города (карта 530, круг радиусом 470 ярдов от центра).
-- Останутся только наши NPC (телепортёр, квестодатель), которые ставятся отдельно.
-- Бэкап в chronicle_backup_creature / chronicle_backup_gameobject, возврат: 06_restore_shattrath.sql.
-- Применить к acore_world, затем перезапустить worldserver.

CREATE TABLE IF NOT EXISTS `chronicle_backup_creature`   LIKE `creature`;
CREATE TABLE IF NOT EXISTS `chronicle_backup_gameobject` LIKE `gameobject`;

SET @cx = -1830, @cy = 5420, @r = 470;

INSERT IGNORE INTO `chronicle_backup_creature`
SELECT * FROM `creature`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r;

INSERT IGNORE INTO `chronicle_backup_gameobject`
SELECT * FROM `gameobject`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r;

DELETE FROM `creature`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r
  AND `id1` < 9100000;

DELETE FROM `gameobject`
WHERE `map` = 530 AND POW(`position_x` - @cx, 2) + POW(`position_y` - @cy, 2) < @r * @r
  AND `id` < 9100000;
