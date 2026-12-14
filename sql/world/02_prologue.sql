SET NAMES utf8mb4;
-- Пролог «Душа без мира»: заклинатели круга призыва.
-- Сцена идёт на Лунной поляне (святилище Ремула) в личной фазе, оригинальный мир не меняется.
-- Применить к acore_world, затем перезапустить worldserver. Скрипт можно запускать повторно.

-- Убрать существ прежней версии пролога (Голос, души, «Расколотая душа»)
DELETE FROM `creature_template`       WHERE `entry` IN (9100001, 9100002, 9100003, 9100004);
DELETE FROM `creature_template_model` WHERE `CreatureID` IN (9100001, 9100002, 9100003, 9100004);
DELETE FROM `creature_template_addon` WHERE `entry` IN (9100001, 9100002, 9100003, 9100004);

-- Заклинатели (диапазон id Хроник: 9100000+). Создаются копированием существующих шаблонов,
-- чтобы не зависеть от порядка столбцов. Не атакуются, без меню наставника, дружелюбны ко всем.
DELETE FROM `creature_template`       WHERE `entry` IN (9100005, 9100006, 9100007, 9100008);
DELETE FROM `creature_template_model` WHERE `CreatureID` IN (9100005, 9100006, 9100007, 9100008);
DELETE FROM `creature_template_addon` WHERE `entry` IN (9100005, 9100006, 9100007, 9100008);

DROP TEMPORARY TABLE IF EXISTS `tmp_ct`;
CREATE TEMPORARY TABLE `tmp_ct` LIKE `creature_template`;

-- Орда: 9100005 шаманы круга, 9100006 старейшина (основа: тауренский шаман-наставник Siln Skychaser 3030)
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

INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`) VALUES
-- шаманы круга: случайная из четырёх моделей тауренов-шаманов (Skychaser, Dawnstrider)
(9100005, 0, 2123,  1,   1, 0),
(9100005, 1, 2102,  1,   1, 0),
(9100005, 2, 2082,  1,   1, 0),
(9100005, 3, 10180, 1,   1, 0),
-- старейшина (Narm Skychaser)
(9100006, 0, 3816,  1.1, 1, 0),
-- друиды круга: эльфийские друиды-наставники (Mardant, Denatharion, Fylerian, Sheldras)
(9100007, 0, 1732,  1,   1, 0),
(9100007, 1, 2250,  1,   1, 0),
(9100007, 2, 2255,  1,   1, 0),
(9100007, 3, 3300,  1,   1, 0),
-- архидруид (Mathrengyl Bearwalker)
(9100008, 0, 2261,  1.1, 1, 0);
