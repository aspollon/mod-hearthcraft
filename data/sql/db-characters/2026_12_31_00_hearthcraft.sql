-- Hearthcraft: dishes that are items of their own, mixtures somebody found, and who knows what how well.
CREATE TABLE IF NOT EXISTS `hearthcraft_dish` (
  `entry` INT UNSIGNED NOT NULL,
  `recipe` VARCHAR(80) NOT NULL COMMENT 's<spell> from a trainer, or the sorted item numbers of a mixture',
  `grade` TINYINT UNSIGNED NOT NULL COMMENT '1 simple, 2 fine, 3 masterful',
  `donor` INT UNSIGNED NOT NULL COMMENT 'item_template whose effect it has',
  `look` INT UNSIGNED NOT NULL COMMENT 'item_template whose icon it has',
  `name` VARCHAR(80) NOT NULL,
  `line` VARCHAR(400) NOT NULL DEFAULT '',
  `dead` TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'taken back; the row stays so that its number is never used again',
  PRIMARY KEY (`entry`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `hearthcraft_recipe` (
  `recipe` VARCHAR(80) NOT NULL,
  `donor` INT UNSIGNED NOT NULL,
  `look` INT UNSIGNED NOT NULL,
  `finder` INT UNSIGNED NOT NULL DEFAULT 0,
  `finder_name` VARCHAR(24) NOT NULL DEFAULT '',
  `name` VARCHAR(80) NOT NULL,
  `line` VARCHAR(400) NOT NULL DEFAULT '',
  PRIMARY KEY (`recipe`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `hearthcraft_known` (
  `guid` INT UNSIGNED NOT NULL,
  `recipe` VARCHAR(80) NOT NULL,
  `grade` TINYINT UNSIGNED NOT NULL DEFAULT 1 COMMENT 'the best this hero made of it',
  PRIMARY KEY (`guid`, `recipe`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
