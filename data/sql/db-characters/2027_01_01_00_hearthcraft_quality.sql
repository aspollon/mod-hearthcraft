-- Hearthcraft: how good a dish is belongs to its recipe now, in the game's own colours. What was found before stays simple;
-- what somebody had cooked masterfully stays epic.
ALTER TABLE `hearthcraft_recipe` ADD COLUMN `quality` TINYINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '1 common, 2 uncommon, 3 rare, 4 epic, 5 legendary' AFTER `look`;
ALTER TABLE `hearthcraft_dish` MODIFY `grade` TINYINT UNSIGNED NOT NULL COMMENT '1 common, 2 uncommon, 3 rare, 4 epic, 5 legendary';
UPDATE `hearthcraft_dish` SET `grade` = 4 WHERE `grade` = 3;
