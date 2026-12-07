SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;
SET time_zone = '+00:00';
SET FOREIGN_KEY_CHECKS = 0;

SET PERSIST event_scheduler = ON;

CREATE DATABASE IF NOT EXISTS wms
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE wms;