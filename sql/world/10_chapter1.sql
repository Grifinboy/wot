SET NAMES utf8mb4;
-- Глава 1 в Чёрных топях (карта 269): «Тени над топью» (Альянс) и «Сквозь портал» (Орда).
-- Существа 9100200–9100239, задания 9100120 (Альянс) и 9100121 (Орда).
-- Сценарий: docs/scenario-act1.md, код: lua/server/chapters/ch1.lua.
-- Применить к acore_world, затем перезапустить worldserver. Скрипт можно запускать повторно.

-- Копия существа: шаблон, модели и снаряжение источника; имя, уровни, сторона, сила — свои
DROP PROCEDURE IF EXISTS `chronicle_copy_npc`;
DELIMITER //
CREATE PROCEDURE `chronicle_copy_npc`(IN src INT UNSIGNED, IN dst INT UNSIGNED, IN nm VARCHAR(100), IN sub VARCHAR(100),
  IN lmin TINYINT UNSIGNED, IN lmax TINYINT UNSIGNED, IN fac SMALLINT UNSIGNED, IN npcf INT UNSIGNED, IN uflags INT UNSIGNED,
  IN hp FLOAT, IN dmg FLOAT)
BEGIN
  DELETE FROM `creature_template`       WHERE `entry` = dst;
  DELETE FROM `creature_template_model` WHERE `CreatureID` = dst;
  DELETE FROM `creature_equip_template` WHERE `CreatureID` = dst;
  DROP TEMPORARY TABLE IF EXISTS `tmp_ct`;
  CREATE TEMPORARY TABLE `tmp_ct` LIKE `creature_template`;
  INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = src;
  UPDATE `tmp_ct` SET `entry` = dst, `name` = nm, `subname` = sub, `minlevel` = lmin, `maxlevel` = lmax,
    `faction` = fac, `npcflag` = npcf, `unit_flags` = uflags, `HealthModifier` = hp, `DamageModifier` = dmg,
    `rank` = 0, `AIName` = '', `ScriptName` = '', `gossip_menu_id` = 0, `lootid` = 0, `pickpocketloot` = 0,
    `skinloot` = 0, `mingold` = 0, `maxgold` = 0, `ExperienceModifier` = 1, `flags_extra` = 0,
    `difficulty_entry_1` = 0, `difficulty_entry_2` = 0, `difficulty_entry_3` = 0, `KillCredit1` = 0, `KillCredit2` = 0,
    `VerifiedBuild` = 0;
  INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
  DROP TEMPORARY TABLE `tmp_ct`;
  INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`)
    SELECT dst, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, 0 FROM `creature_template_model` WHERE `CreatureID` = src;
  INSERT INTO `creature_equip_template` (`CreatureID`, `ID`, `ItemID1`, `ItemID2`, `ItemID3`, `VerifiedBuild`)
    SELECT dst, `ID`, `ItemID1`, `ItemID2`, `ItemID3`, 0 FROM `creature_equip_template` WHERE `CreatureID` = src;
END //
DELIMITER ;

-- Стороны: 11 — Штормград (союзники Альянса), 29 — Оргриммар (союзники Орды), 14 — враги для всех, 35 — дружелюбные.
-- unit_flags 2 — нельзя атаковать (декорации и герои лора).
--                          источник   id      имя                              подпись                 уровни сторона меню флаги здоровье урон
-- Альянс
CALL `chronicle_copy_npc`(240,   9100200, 'Капитан Маркус Делейн',        'Разведка Штормграда',  5, 5, 11, 2, 0, 15, 1);
CALL `chronicle_copy_npc`(820,   9100201, 'Разведчик Штормграда',         '',                     4, 4, 11, 0, 0, 2, 1);
CALL `chronicle_copy_npc`(16865, 9100202, 'Раненый разведчик Хэлм',       'Разведка Штормграда',  3, 3, 11, 0, 2, 1, 1);
CALL `chronicle_copy_npc`(440,   9100203, 'Орк-разведчик',                'Клан Чёрной Горы',     2, 3, 14, 0, 0, 1, 0.8);
CALL `chronicle_copy_npc`(4463,  9100204, 'Чернокнижник-послушник',       'Клан Чёрной Горы',     3, 3, 14, 0, 0, 0.8, 0.8);
CALL `chronicle_copy_npc`(16599, 9100205, 'Волчий всадник',               'Клан Чёрной Горы',     3, 3, 14, 0, 0, 1.5, 1);
CALL `chronicle_copy_npc`(334,   9100206, 'Гракк Пожиратель Пепла',       'Клан Чёрной Горы',     4, 4, 14, 0, 0, 6, 1.3);
CALL `chronicle_copy_npc`(7055,  9100207, 'Ворг Чёрной Горы',             '',                     2, 2, 14, 0, 0, 0.8, 0.8);
CALL `chronicle_copy_npc`(1748,  9100208, 'Андуин Лотар',                 'Защитник Штормграда',  10, 10, 11, 2, 2, 10, 1);
CALL `chronicle_copy_npc`(16864, 9100209, 'Всадник Лотара',               'Штормград',            8, 8, 11, 0, 2, 3, 1);
-- Орда
CALL `chronicle_copy_npc`(3296,  9100210, 'Сотник Грош Камнелом',         'Клан Чёрной Горы',     5, 5, 29, 2, 0, 15, 1);
CALL `chronicle_copy_npc`(3296,  9100211, 'Воин Орды',                    'Клан Чёрной Горы',     4, 4, 29, 0, 0, 2, 1);
CALL `chronicle_copy_npc`(1417,  9100212, 'Болотный кроколиск',           '',                     2, 3, 14, 0, 0, 0.8, 0.8);
CALL `chronicle_copy_npc`(820,   9100213, 'Разведчик Штормграда',         'Разведка Штормграда',  2, 3, 14, 0, 0, 1, 0.8);
CALL `chronicle_copy_npc`(6237,  9100214, 'Лучник Штормграда',            'Разведка Штормграда',  3, 3, 14, 0, 0, 0.8, 0.8);
CALL `chronicle_copy_npc`(240,   9100215, 'Капитан Маркус Делейн',        'Разведка Штормграда',  4, 4, 14, 0, 0, 6, 1.2);
CALL `chronicle_copy_npc`(17012, 9100216, 'Оргрим Молот Рока',            'Правая рука вождя',    10, 10, 29, 2, 2, 10, 1);
-- Невидимые: «якорь» главы и отметки целей заданий (никогда не ставятся в мир, кроме якоря)
CALL `chronicle_copy_npc`(12999, 9100230, 'Странное оружие',              '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100231, 'Огромный след',                '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100232, 'Пропавшие разведчики',         '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100233, 'Сухой холм',                   '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100234, 'Чистая вода',                  '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100235, 'Старые руины',                 '', 1, 1, 35, 0, 33587968, 1, 1);
CALL `chronicle_copy_npc`(12999, 9100239, 'Якорь главы',                  '', 1, 1, 35, 0, 33587968, 1, 1);
UPDATE `creature_template` SET `flags_extra` = 130 WHERE `entry` IN (9100230, 9100231, 9100232, 9100233, 9100234, 9100235, 9100239);
DROP PROCEDURE `chronicle_copy_npc`;

-- Задания глав
DELETE FROM `quest_template`        WHERE `ID` IN (9100120, 9100121);
DELETE FROM `quest_template_addon`  WHERE `ID` IN (9100120, 9100121);
DELETE FROM `quest_offer_reward`    WHERE `ID` IN (9100120, 9100121);
DELETE FROM `quest_request_items`   WHERE `ID` IN (9100120, 9100121);
DELETE FROM `creature_queststarter` WHERE `quest` IN (9100120, 9100121);
DELETE FROM `creature_questender`   WHERE `quest` IN (9100120, 9100121);

INSERT INTO `quest_template`
  (`ID`, `QuestType`, `QuestLevel`, `MinLevel`, `QuestSortID`, `RewardXPDifficulty`, `Flags`, `AllowableRaces`,
   `LogTitle`, `LogDescription`, `QuestDescription`, `AreaDescription`, `QuestCompletionLog`,
   `RequiredNpcOrGo1`, `RequiredNpcOrGo2`, `RequiredNpcOrGo3`, `RequiredNpcOrGoCount1`, `RequiredNpcOrGoCount2`, `RequiredNpcOrGoCount3`,
   `ObjectiveText1`, `ObjectiveText2`, `ObjectiveText3`)
VALUES
(9100120, 2, 3, 1, 2366, 0, 0, 1101, 'Тени над топью',
 'Найдите следы пропавшего дозора у заставы, переживите нападение и доложите Андуину Лотару.',
 'Три дня назад мой дозор ушёл в топи и не вернулся. Обойдите заставу и найдите, что с ними стало. Любой след, любую мелочь.',
 '', 'Доложите Андуину Лотару.',
 9100230, 9100231, 9100232, 1, 1, 1, 'Странное оружие осмотрено', 'Огромный след найден', 'Пропавшие разведчики найдены'),
(9100121, 2, 3, 1, 2366, 0, 0, 690, 'Сквозь портал',
 'Найдите место для лагеря, удержите его и встретьте Оргрима Молота Рока.',
 'Мы первые, кто прошёл. За нами придёт вся Орда, и ей нужно где-то встать. Найди мне высоту, воду и укрытие.',
 '', 'Встретьте Оргрима Молота Рока.',
 9100233, 9100234, 9100235, 1, 1, 1, 'Сухой холм', 'Чистая вода', 'Старые руины');

-- Засчитываются ещё и событием: конец главы (скрипт)
INSERT INTO `quest_template_addon` (`ID`, `SpecialFlags`) VALUES (9100120, 2), (9100121, 2);
INSERT INTO `quest_request_items` (`ID`, `EmoteOnComplete`, `EmoteOnIncomplete`, `CompletionText`) VALUES
(9100120, 1, 1, 'Что ты $gвидел:видела; в топях?'),
(9100121, 1, 1, 'Ты $gстоял:стояла; в первом бою этого мира?');
INSERT INTO `quest_offer_reward` (`ID`, `Emote1`, `RewardText`) VALUES
(9100120, 1, 'Ты $gвыжил:выжила; там, где погибли опытные воины. Расскажи мне всё, что $gвидел:видела;.'),
(9100121, 1, 'Ты $gстоял:стояла; здесь, когда этот мир впервые поднял на нас оружие. Я запомню.');

INSERT INTO `creature_queststarter` (`id`, `quest`) VALUES (9100200, 9100120), (9100210, 9100121);
INSERT INTO `creature_questender`   (`id`, `quest`) VALUES (9100208, 9100120), (9100216, 9100121);
