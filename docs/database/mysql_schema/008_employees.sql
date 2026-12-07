CREATE TABLE
    IF NOT EXISTS `employees` (
        `id` BIGINT UNSIGNED NOT NULL,
        `employee_number` VARCHAR(31) NOT NULL,
        `first_name` VARCHAR(127) NOT NULL,
        `middle_name` VARCHAR(127) NULL DEFAULT NULL,
        `last_name` VARCHAR(127) NULL DEFAULT NULL,
        `phone_number` VARCHAR(31) NULL DEFAULT NULL,
        `address` VARCHAR(255) NULL DEFAULT NULL,
        `supervisor_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_employees_employee_number` (`employee_number`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_employees_supervisor_id` (`supervisor_id`),
        KEY `idx_employees_last_name_first_name` (`last_name`, `first_name`),
        CONSTRAINT `fk_employees_user` FOREIGN KEY (`id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE RESTRICT,
        CONSTRAINT `fk_employees_supervisor_id` FOREIGN KEY (`supervisor_id`) REFERENCES `employees` (`id`) ON DELETE SET NULL ON UPDATE RESTRICT
    );
