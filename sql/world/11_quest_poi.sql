SET NAMES utf8mb4;
-- Метки заданий на карте мира (quest POI) для Шаттрата: «Голос наару» и «Начало начал» — у А'дала.
-- Координаты берутся из базы: где стоит А'дал (9100011), поставленный командой .npc add.
-- Поэтому применять ПОСЛЕ того, как А'дал поставлен; если его переставили — применить снова.
-- Внутри Чёрных топей метки не показываются: у клиента 3.3.5a нет карты этого подземелья,
-- там цели видны только в списке заданий под миникартой.
-- Применить к acore_world, затем перезапустить worldserver (метки загружаются при старте).

DELETE FROM `quest_poi`        WHERE `QuestID` IN (9100100, 9100101, 9100102, 9100103);
DELETE FROM `quest_poi_points` WHERE `QuestID` IN (9100100, 9100101, 9100102, 9100103);

-- Карта 530 (Запределье), область карты мира 481 (Шаттрат).
-- ObjectiveIndex -1 — где сдать задание; 0 — где цель (портал перед А'далом).
INSERT INTO `quest_poi` (`QuestID`, `id`, `ObjectiveIndex`, `MapID`, `WorldMapAreaId`, `Floor`, `Priority`, `Flags`, `VerifiedBuild`)
SELECT q.`id`, 0, -1, 530, 481, 0, 0, 7, 0
FROM (SELECT 9100101 AS `id` UNION ALL SELECT 9100102 UNION ALL SELECT 9100100 UNION ALL SELECT 9100103) q
WHERE EXISTS (SELECT 1 FROM `creature` WHERE `id` = 9100011);

INSERT INTO `quest_poi` (`QuestID`, `id`, `ObjectiveIndex`, `MapID`, `WorldMapAreaId`, `Floor`, `Priority`, `Flags`, `VerifiedBuild`)
SELECT q.`id`, 1, 0, 530, 481, 0, 0, 3, 0
FROM (SELECT 9100100 AS `id` UNION ALL SELECT 9100103) q
WHERE EXISTS (SELECT 1 FROM `creature` WHERE `id` = 9100011);

INSERT INTO `quest_poi_points` (`QuestID`, `Idx1`, `Idx2`, `X`, `Y`, `VerifiedBuild`)
SELECT q.`id`, q.`idx`, 0, ROUND(c.`position_x`), ROUND(c.`position_y`), 0
FROM (SELECT 9100101 AS `id`, 0 AS `idx` UNION ALL SELECT 9100102, 0 UNION ALL SELECT 9100100, 0
      UNION ALL SELECT 9100103, 0 UNION ALL SELECT 9100100, 1 UNION ALL SELECT 9100103, 1) q
JOIN (SELECT `position_x`, `position_y` FROM `creature` WHERE `id` = 9100011 LIMIT 1) c;
