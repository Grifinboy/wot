SET NAMES utf8mb4;
-- Хранитель Хроник (9100010) и первый квест «Начало начал» (9100100).
-- Хранитель стоит в Шаттрате (ставится в игре: .npc add 9100010) и отправляет призванных в эхо Тёмного портала
-- (Чёрные топи, карта 269). Квест засчитывается по прибытии в эхо, сдаётся Хранителю там же.
-- Применить к acore_world, затем перезапустить worldserver. Скрипт можно запускать повторно.

-- Существо: копия Са'ата (20201, Хранители времени, бронзовая стая) с его моделью
DELETE FROM `creature_template`       WHERE `entry` = 9100010;
DELETE FROM `creature_template_model` WHERE `CreatureID` = 9100010;
DROP TEMPORARY TABLE IF EXISTS `tmp_ct`;
CREATE TEMPORARY TABLE `tmp_ct` LIKE `creature_template`;
INSERT INTO `tmp_ct` SELECT * FROM `creature_template` WHERE `entry` = 20201;
UPDATE `tmp_ct` SET `entry` = 9100010, `name` = 'Хранитель Хроник', `subname` = 'Летопись Азерота',
  `AIName` = '', `ScriptName` = '', `minlevel` = 80, `maxlevel` = 80, `faction` = 35,
  `npcflag` = 3, `gossip_menu_id` = 0, `unit_flags` = 2, `lootid` = 0, `mingold` = 0, `maxgold` = 0, `VerifiedBuild` = 0;
INSERT INTO `creature_template` SELECT * FROM `tmp_ct`;
DROP TEMPORARY TABLE `tmp_ct`;
INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`)
VALUES (9100010, 0, 19411, 1, 1, 0);

-- Тексты меню (шапка окна разговора)
DELETE FROM `npc_text` WHERE `ID` IN (9100010, 9100011);
INSERT INTO `npc_text` (`ID`, `text0_0`, `text0_1`, `Probability0`) VALUES
(9100010,
 'Приветствую, $N. Я храню Хроники Азерота — память этого мира, какой она была прежде, чем её начали переписывать.$B$BКаждая страница здесь — эхо. Войди в него, и прошлое примет тебя как своего.',
 'Приветствую, $N. Я храню Хроники Азерота — память этого мира, какой она была прежде, чем её начали переписывать.$B$BКаждая страница здесь — эхо. Войди в него, и прошлое примет тебя как своего.', 1),
(9100011,
 'Чёрные топи. Здесь, у подножия Тёмного портала, началась история, которую тебе предстоит увидеть.$B$BКогда захочешь вернуться в Шаттрат, скажи мне.',
 'Чёрные топи. Здесь, у подножия Тёмного портала, началась история, которую тебе предстоит увидеть.$B$BКогда захочешь вернуться в Шаттрат, скажи мне.', 1);

-- Квест «Начало начал»
DELETE FROM `quest_template`        WHERE `ID` = 9100100;
DELETE FROM `quest_template_addon`  WHERE `ID` = 9100100;
DELETE FROM `quest_offer_reward`    WHERE `ID` = 9100100;
DELETE FROM `quest_request_items`   WHERE `ID` = 9100100;
DELETE FROM `creature_queststarter` WHERE `quest` = 9100100;
DELETE FROM `creature_questender`   WHERE `quest` = 9100100;

INSERT INTO `quest_template`
  (`ID`, `QuestType`, `QuestLevel`, `MinLevel`, `QuestSortID`, `RewardXPDifficulty`, `Flags`, `AllowableRaces`,
   `LogTitle`, `LogDescription`, `QuestDescription`, `AreaDescription`, `QuestCompletionLog`)
VALUES
(9100100, 2, 1, 1, 3703, 5, 0, 0,
 'Начало начал',
 'Войдите в эхо Тёмного портала. Хранитель Хроник откроет вам путь.',
 'Ты $gпришёл:пришла; из другого мира, и поэтому видишь то, чего не видят здешние. Память Азерота меркнет: кто-то стирает и переписывает её страницы.$B$BВсякая история с чего-то начинается. История этого мира, какой её знают ныне живущие, началась в чёрных болотах, где орки впервые прошли сквозь Тёмный портал.$B$BЯ открою тебе путь в эхо тех дней. Смотри внимательно и запоминай. То, что ты увидишь, — правда, пока её помнит хоть кто-то.',
 '',
 'Поговорите с Хранителем Хроник.');

-- Засчитывается событием (скрипт отмечает квест выполненным по прибытии в эхо)
INSERT INTO `quest_template_addon` (`ID`, `SpecialFlags`) VALUES (9100100, 2);

INSERT INTO `quest_request_items` (`ID`, `EmoteOnComplete`, `EmoteOnIncomplete`, `CompletionText`) VALUES
(9100100, 1, 1, 'Путь ещё не пройден, $N. Эхо ждёт.');
INSERT INTO `quest_offer_reward` (`ID`, `Emote1`, `RewardText`) VALUES
(9100100, 2, 'Ты стоишь там, где всё началось. Воздух здесь ещё помнит дым первых костров Орды.$B$BЭхо пробуждается медленно. Когда оно оживёт, ты увидишь Первую войну своими глазами.');

INSERT INTO `creature_queststarter` (`id`, `quest`) VALUES (9100010, 9100100);
INSERT INTO `creature_questender`   (`id`, `quest`) VALUES (9100010, 9100100);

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
