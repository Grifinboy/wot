SET NAMES utf8mb4;
-- Начало пути в Шаттрате: проводники фракций → наару А'дал → портал в эхо Тёмного портала (Чёрные топи, карта 269).
--   9100020 Селария Солнечный Ветер (эльфийка крови, Орда)   — квест 9100101 «Голос наару»
--   9100021 Анахорет Келиара (дренейка, Альянс)               — квест 9100102 «Голос наару»
--   9100011 А'дал (наару, обе фракции)                         — квест «Начало начал»: 9100103 Орда, 9100100 Альянс
--   GO 9100030 портал в эхо, 9100031 закрытые порталы (будущие главы), 9100032 портал назад в Шаттрат
-- NPC ставятся в игре: .npc add <entry>. Порталы создаёт скрипт lua/server/hub/adal.lua.
-- Применить к acore_world, затем перезапустить worldserver. Скрипт можно запускать повторно.

-- Убрать прежнего «Хранителя Хроник»
DELETE FROM `creature`                WHERE `id` = 9100010;
DELETE FROM `creature_template`       WHERE `entry` = 9100010;
DELETE FROM `creature_template_model` WHERE `CreatureID` = 9100010;
DELETE FROM `npc_text`                WHERE `ID` = 9100010;

-- Существа (копии шаблонов Шаттрата с их моделями)
DELETE FROM `creature_template`       WHERE `entry` IN (9100011, 9100020, 9100021);
DELETE FROM `creature_template_model` WHERE `CreatureID` IN (9100011, 9100020, 9100021);
DROP TEMPORARY TABLE IF EXISTS `tmp_ct`;
CREATE TEMPORARY TABLE `tmp_ct` LIKE `creature_template`;

INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 18481; -- A'dal
UPDATE `tmp_ct` SET `entry` = 9100011, `name` = 'А''дал', `subname` = 'Наару', `gossip_menu_id` = 9100011;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 18531; -- Magistrix Fyalenn
UPDATE `tmp_ct` SET `entry` = 9100020, `name` = 'Селария Солнечный Ветер', `subname` = 'Проводница призванных', `gossip_menu_id` = 9100020;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DELETE FROM `tmp_ct`;

INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 19467; -- Anchorite Karja
UPDATE `tmp_ct` SET `entry` = 9100021, `name` = 'Анахорет Келиара', `subname` = 'Проводница призванных', `gossip_menu_id` = 9100021;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DROP TEMPORARY TABLE `tmp_ct`;

UPDATE `creature_template` SET `AIName` = '', `ScriptName` = '', `faction` = 35, `npcflag` = 3, `unit_flags` = 2,
  `lootid` = 0, `mingold` = 0, `maxgold` = 0, `VerifiedBuild` = 0
WHERE `entry` IN (9100011, 9100020, 9100021);

INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`) VALUES
(9100011, 0, 18135, 1, 1, 0),  -- А'дал
(9100020, 0, 17878, 1, 1, 0),  -- эльфийка крови
(9100021, 0, 18903, 1, 1, 0);  -- дренейка

-- Тексты меню
DELETE FROM `npc_text`    WHERE `ID` IN (9100011, 9100020, 9100021);
DELETE FROM `gossip_menu` WHERE `MenuID` IN (9100011, 9100020, 9100021);
INSERT INTO `npc_text` (`ID`, `text0_0`, `text0_1`, `Probability0`) VALUES
(9100011,
 'Свет внутри тебя ещё не привык к этому миру, $N. Это пройдёт.$B$BПамять Азерота — книга, и кто-то вырывает из неё страницы. Я открою их тебе одну за другой.',
 'Свет внутри тебя ещё не привык к этому миру, $N. Это пройдёт.$B$BПамять Азерота — книга, и кто-то вырывает из неё страницы. Я открою их тебе одну за другой.', 1),
(9100020,
 'Шаттрат под защитой наару. Здесь тебя никто не тронет, $N.$B$BЯ встречаю тех, кто приходит в столпе света. Таких, как ты, становится больше.',
 'Шаттрат под защитой наару. Здесь тебя никто не тронет, $N.$B$BЯ встречаю тех, кто приходит в столпе света. Таких, как ты, становится больше.', 1),
(9100021,
 'Да пребудет с тобой Свет, $N.$B$BЯ встречаю души, которых зовёт А''дал. Ты не $gпервый:первая; из них и, боюсь, не $gпоследний:последняя;.',
 'Да пребудет с тобой Свет, $N.$B$BЯ встречаю души, которых зовёт А''дал. Ты не $gпервый:первая; из них и, боюсь, не $gпоследний:последняя;.', 1);
INSERT INTO `gossip_menu` (`MenuID`, `TextID`) VALUES (9100011, 9100011), (9100020, 9100020), (9100021, 9100021);

-- Порталы
DELETE FROM `gameobject_template`       WHERE `entry` IN (9100030, 9100031, 9100032);
DELETE FROM `gameobject_template_addon` WHERE `entry` IN (9100030, 9100031, 9100032);
INSERT INTO `gameobject_template` (`entry`, `type`, `displayId`, `name`, `size`, `VerifiedBuild`) VALUES
(9100030, 10, 4396, 'Эхо: Тёмный портал', 1, 0),   -- открытый портал главы (синий портал мага)
(9100031, 5,  9530, 'Закрытая страница', 1, 0),    -- будущие главы: светлый вихрь, не нажимается
(9100032, 10, 4396, 'Портал в Шаттрат', 1, 0);
INSERT INTO `gameobject_template_addon` (`entry`, `faction`, `flags`) VALUES
(9100030, 35, 0), (9100031, 35, 16), (9100032, 35, 0);  -- 16 = нельзя выбрать

-- Квесты
DELETE FROM `quest_template`        WHERE `ID` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `quest_template_addon`  WHERE `ID` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `quest_offer_reward`    WHERE `ID` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `quest_request_items`   WHERE `ID` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `creature_queststarter` WHERE `quest` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `creature_questender`   WHERE `quest` IN (9100100, 9100101, 9100102, 9100103);

-- Расы: Орда 690 (орк, нежить, таурен, тролль, эльф крови), Альянс 1101 (человек, дворф, ночной эльф, гном, дреней)
INSERT INTO `quest_template`
  (`ID`, `QuestType`, `QuestLevel`, `MinLevel`, `QuestSortID`, `RewardXPDifficulty`, `Flags`, `AllowableRaces`,
   `LogTitle`, `LogDescription`, `QuestDescription`, `AreaDescription`, `QuestCompletionLog`)
VALUES
(9100101, 2, 1, 1, 3703, 1, 0, 690, 'Голос наару',
 'Поговорите с А''далом на Террасе Света.',
 'Ты $gочнулся:очнулась;? Хорошо. Не бойся: Шаттрат под защитой наару.$B$BЯ видела, как ты $gпоявился:появилась; — в столпе света, прямо на Террасе. Так приходят только те, кого зовёт сам А''дал.$B$BОн ждёт тебя. Не заставляй наару ждать.',
 '', 'Поговорите с А''далом.'),
(9100102, 2, 1, 1, 3703, 1, 0, 1101, 'Голос наару',
 'Поговорите с А''далом на Террасе Света.',
 'Не бойся, $N. Ты среди друзей, а над этим городом сияет Свет наару.$B$BА''дал указал мне на тебя ещё до того, как ты $gпоявился:появилась;. Он знает, зачем ты здесь, и хочет сказать тебе это сам.$B$BПодойди к нему.',
 '', 'Поговорите с А''далом.'),
(9100103, 2, 1, 1, 3703, 5, 0, 690, 'Начало начал',
 'Войдите в портал, открытый А''далом.',
 'Память Азерота меркнет. Кто-то переписывает её страницы, и живущие не замечают подмены. Ты — видишь.$B$BВсякая история с чего-то начинается. Я открою перед тобой первую страницу.$B$BВойди в портал. Там ты всё поймёшь сам.',
 '', 'Вернитесь к А''далу в Шаттрат.'),
(9100100, 2, 1, 1, 3703, 5, 0, 1101, 'Начало начал',
 'Войдите в портал, открытый А''далом.',
 'Память Азерота меркнет. Кто-то переписывает её страницы, и живущие не замечают подмены. Ты — видишь.$B$BВсякая история с чего-то начинается. Я открою перед тобой первую страницу.$B$BВойди в портал. Там ты всё поймёшь сам.',
 '', 'Вернитесь к А''далу в Шаттрат.');

-- «Начало начал» открывается после «Голоса наару» и засчитывается событием (вход в эхо)
INSERT INTO `quest_template_addon` (`ID`, `PrevQuestID`, `SpecialFlags`) VALUES
(9100101, 0, 0), (9100102, 0, 0), (9100103, 9100101, 2), (9100100, 9100102, 2);

INSERT INTO `quest_request_items` (`ID`, `EmoteOnComplete`, `EmoteOnIncomplete`, `CompletionText`) VALUES
(9100103, 1, 1, 'Портал ждёт тебя, $N.'),
(9100100, 1, 1, 'Портал ждёт тебя, $N.');
INSERT INTO `quest_offer_reward` (`ID`, `Emote1`, `RewardText`) VALUES
(9100101, 2, 'Ты $gпришёл:пришла;. Я ждал тебя, душа из другого мира.'),
(9100102, 2, 'Ты $gпришёл:пришла;. Я ждал тебя, душа из другого мира.'),
(9100103, 1, 'Ты $gувидел:увидела; начало. Теперь ты знаешь, зачем я тебя позвал.'),
(9100100, 1, 'Ты $gувидел:увидела; начало. Теперь ты знаешь, зачем я тебя позвал.');

INSERT INTO `creature_queststarter` (`id`, `quest`) VALUES
(9100020, 9100101), (9100021, 9100102), (9100011, 9100103), (9100011, 9100100);
INSERT INTO `creature_questender` (`id`, `quest`) VALUES
(9100011, 9100101), (9100011, 9100102), (9100011, 9100103), (9100011, 9100100);

-- Вход в Чёрные топи с 1-го уровня и без квеста «Возвращение к Андорму» (обычная сложность).
-- Прежние значения сохраняются в chronicle_backup_access; возврат — в 09_restore_black_morass.sql.
CREATE TABLE IF NOT EXISTS `chronicle_backup_access` LIKE `dungeon_access_requirements`;
INSERT IGNORE INTO `chronicle_backup_access`
SELECT r.* FROM `dungeon_access_requirements` r
JOIN `dungeon_access_template` t ON t.`id` = r.`dungeon_access_id`
WHERE t.`map_id` = 269 AND t.`difficulty` = 0;
DELETE r FROM `dungeon_access_requirements` r
JOIN `dungeon_access_template` t ON t.`id` = r.`dungeon_access_id`
WHERE t.`map_id` = 269 AND t.`difficulty` = 0;
UPDATE `dungeon_access_template` SET `min_level` = 1 WHERE `map_id` = 269 AND `difficulty` = 0;
