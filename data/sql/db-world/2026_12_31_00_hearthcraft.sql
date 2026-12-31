-- What is left when a dish burns.
DELETE FROM `item_template` WHERE `entry` = 9907010;
INSERT INTO `item_template` (`entry`, `class`, `subclass`, `SoundOverrideSubclass`, `name`, `displayid`, `Quality`, `Flags`, `BuyCount`, `BuyPrice`, `SellPrice`, `InventoryType`, `AllowableClass`, `AllowableRace`, `ItemLevel`, `RequiredLevel`, `maxcount`, `stackable`, `bonding`, `description`, `Material`) VALUES
(9907010, 15, 0, -1, 'Charred Mush', 5347, 0, 0, 1, 0, 1, 0, -1, -1, 1, 0, 0, 20, 0, 'It was something, once. The pigs might still take it.', 4);
