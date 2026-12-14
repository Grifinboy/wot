-- Пролог «Душа без мира»: подготовка карты Кузни Душ (632) и существ пролога.
-- Применить к acore_world. Скрипт можно запускать повторно.

-- 1. Бэкап и очистка оригинальных спавнов на карте 632
CREATE TABLE IF NOT EXISTS `chronicle_backup_creature`   LIKE `creature`;
CREATE TABLE IF NOT EXISTS `chronicle_backup_gameobject` LIKE `gameobject`;
INSERT IGNORE INTO `chronicle_backup_creature`   SELECT * FROM `creature`   WHERE `map` = 632;
INSERT IGNORE INTO `chronicle_backup_gameobject` SELECT * FROM `gameobject` WHERE `map` = 632;
DELETE FROM `creature`   WHERE `map` = 632;
DELETE FROM `gameobject` WHERE `map` = 632;

-- 2. Отключить оригинальный C++-скрипт инстанса (вступительное событие с Джайной/Сильваной и т. п.)
UPDATE `instance_template` SET `script` = '' WHERE `map` = 632;

-- 3. Снять требования к входу (обычная сложность): с 1 уровня, без порога уровня предметов
UPDATE `dungeon_access_template`
SET `min_level` = 1, `max_level` = 0, `min_avg_item_level` = 0
WHERE `map_id` = 632 AND `difficulty` = 0;
DELETE r FROM `dungeon_access_requirements` r
JOIN `dungeon_access_template` t ON t.`id` = r.`dungeon_access_id`
WHERE t.`map_id` = 632 AND t.`difficulty` = 0;

-- 4. Существа пролога (диапазон id Хроник: 9100000+)
--    Создаются копированием существующих шаблонов, чтобы не зависеть от порядка столбцов.
DELETE FROM `creature_template`       WHERE `entry` IN (9100001, 9100002, 9100003, 9100004, 9100005, 9100006, 9100007, 9100008);
DELETE FROM `creature_template_model` WHERE `CreatureID` IN (9100001, 9100002, 9100003, 9100004, 9100005, 9100006, 9100007, 9100008);

DROP TEMPORARY TABLE IF EXISTS `tmp_ct`;
CREATE TEMPORARY TABLE `tmp_ct` LIKE `creature_template`;

-- 9100001: «Голос» для Альянса, 9100004: «Голос» для Орды (оба — видимый шар Света, отличаются подписью)
-- Основа: Invisible Stalker 15214. Видимые (без флага триггера), не выбираются и не атакуются.
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 15214;
UPDATE `tmp_ct` SET `entry` = 9100001, `name` = 'Голос', `subname` = 'Свет', `AIName` = '', `ScriptName` = '',
  `minlevel` = 80, `maxlevel` = 80, `faction` = 35, `unit_flags` = 33554434, `flags_extra` = 0, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
UPDATE `tmp_ct` SET `entry` = 9100004, `subname` = 'Предки';
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

-- 9100002: «Бесформенная душа» (основа: Lost Soul 1531)
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 1531;
UPDATE `tmp_ct` SET `entry` = 9100002, `name` = 'Бесформенная душа', `subname` = '', `AIName` = '', `ScriptName` = '',
  `minlevel` = 1, `maxlevel` = 1, `faction` = 14, `rank` = 0, `lootid` = 0, `mingold` = 0, `maxgold` = 0,
  `HealthModifier` = 0.6, `DamageModifier` = 0.4, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

-- 9100003: «Расколотая душа» (мини-босс пролога, основа: Lost Soul 1531)
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 1531;
UPDATE `tmp_ct` SET `entry` = 9100003, `name` = 'Расколотая душа', `subname` = 'Испытание', `AIName` = '', `ScriptName` = '',
  `minlevel` = 2, `maxlevel` = 2, `faction` = 14, `rank` = 0, `lootid` = 0, `mingold` = 0, `maxgold` = 0,
  `HealthModifier` = 1.6, `DamageModifier` = 0.5, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

-- 9100005: шаманы круга, 9100006: старейшина (основа: тауренский шаман-наставник Siln Skychaser 3030)
-- Не атакуются, без меню наставника; дружелюбны ко всем.
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 3030;
UPDATE `tmp_ct` SET `entry` = 9100005, `name` = 'Шаман круга', `subname` = 'Зов предков', `AIName` = '', `ScriptName` = '',
  `minlevel` = 60, `maxlevel` = 60, `faction` = 35, `npcflag` = 0, `gossip_menu_id` = 0, `unit_flags` = 2,
  `lootid` = 0, `mingold` = 0, `maxgold` = 0, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
UPDATE `tmp_ct` SET `entry` = 9100006, `name` = 'Старейшина Тахо Голос Предков', `subname` = 'Призывающий души';
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

-- Альянс: 9100007 друиды круга, 9100008 архидруид (основа: эльфийский друид-наставник Mathrengyl Bearwalker 4217)
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 4217;
UPDATE `tmp_ct` SET `entry` = 9100007, `name` = 'Друид круга', `subname` = 'Кенарийский круг', `AIName` = '', `ScriptName` = '',
  `minlevel` = 60, `maxlevel` = 60, `faction` = 35, `npcflag` = 0, `gossip_menu_id` = 0, `unit_flags` = 2,
  `lootid` = 0, `mingold` = 0, `maxgold` = 0, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
UPDATE `tmp_ct` SET `entry` = 9100008, `name` = 'Архидруид Лаэлин Зов Луны', `subname` = 'Призывающий души';
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DROP TEMPORARY TABLE `tmp_ct`;

-- Модели: Голос у обеих фракций = шар Света (Razaani Light Orb, 17200),
-- души — огоньки: призрачный огонёк (Wisp Ghost Visual, 1825) и большой древний огонёк (Ancient Wisp, 17607, x1.5)
INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`) VALUES
(9100001, 0, 17200, 1,   1, 0),
(9100004, 0, 17200, 1,   1, 0),
(9100002, 0, 1825,  1,   1, 0),
(9100003, 0, 17607, 0.6, 1, 0),
-- шаманы круга: случайная из четырёх моделей тауренов-шаманов (Skychaser, Dawnstrider)
(9100005, 0, 2123,  1,   1, 0),
(9100005, 1, 2102,  1,   1, 0),
(9100005, 2, 2082,  1,   1, 0),
(9100005, 3, 10180, 1,   1, 0),
-- старейшина (Narm Skychaser)
(9100006, 0, 3816,  1.1, 1, 0),
-- Альянс: друиды круга — эльфийские друиды-наставники (Mardant, Denatharion, Fylerian, Sheldras)
(9100007, 0, 1732,  1,   1, 0),
(9100007, 1, 2250,  1,   1, 0),
(9100007, 2, 2255,  1,   1, 0),
(9100007, 3, 3300,  1,   1, 0),
-- архидруид (Mathrengyl Bearwalker)
(9100008, 0, 2261,  1.1, 1, 0);

-- Убрать возможные аддоны/ауры, унаследованные по entry (у новых entry их нет, но на случай повторного запуска)
DELETE FROM `creature_template_addon` WHERE `entry` IN (9100001, 9100002, 9100003, 9100004, 9100005, 9100006, 9100007, 9100008);
