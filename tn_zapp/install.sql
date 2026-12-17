CREATE TABLE IF NOT EXISTS `tn_zapp_profiles` (
    `citizenid` varchar(100) NOT NULL,
    `name` varchar(100) NOT NULL,
    `bio` varchar(160) NOT NULL DEFAULT '',
    `avatar` varchar(2048) NOT NULL DEFAULT '',
    `rate` decimal(8,2) DEFAULT NULL,
    PRIMARY KEY (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `tn_zapp_rides` (
    `id` int unsigned NOT NULL AUTO_INCREMENT,
    `passenger` varchar(100) NOT NULL,
    `driver` varchar(100) DEFAULT NULL,
    `status` varchar(20) NOT NULL,
    `fare` int unsigned NOT NULL,
    `held` int unsigned NOT NULL DEFAULT 0,
    `refunded` int unsigned NOT NULL DEFAULT 0,
    `paid` int unsigned NOT NULL DEFAULT 0,
    `rating` tinyint unsigned DEFAULT NULL,
    `tip` int unsigned NOT NULL DEFAULT 0,
    `tip_state` varchar(16) NOT NULL DEFAULT 'none',
    `data` longtext NOT NULL,
    `created_at` int unsigned NOT NULL,
    PRIMARY KEY (`id`),
    KEY `passenger_created` (`passenger`, `created_at`),
    KEY `driver_created` (`driver`, `created_at`),
    KEY `status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
