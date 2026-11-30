-- --------------------------------------------------------
-- Host:                         127.0.0.1
-- Server version:               10.6.4-MariaDB - mariadb.org binary distribution
-- Server OS:                    Win64
-- HeidiSQL Version:             12.11.0.7065
-- --------------------------------------------------------

/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET NAMES utf8 */;
/*!50503 SET NAMES utf8mb4 */;
/*!40103 SET @OLD_TIME_ZONE=@@TIME_ZONE */;
/*!40103 SET TIME_ZONE='+00:00' */;
/*!40014 SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0 */;
/*!40101 SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO' */;
/*!40111 SET @OLD_SQL_NOTES=@@SQL_NOTES, SQL_NOTES=0 */;


-- Dumping database structure for www10000ver6
DROP DATABASE IF EXISTS `www10000ver6`;
CREATE DATABASE IF NOT EXISTS `www10000ver6` /*!40100 DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci */;
USE `www10000ver6`;

-- Dumping structure for table www10000ver6.alternative_readings
CREATE TABLE IF NOT EXISTS `alternative_readings` (
  `alternative_readings_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `spellings_id` int(11) DEFAULT NULL,
  `personal_names_id` int(11) DEFAULT NULL,
  PRIMARY KEY (`alternative_readings_id`),
  KEY `spellings_idx_idx` (`spellings_id`),
  KEY `personal_names_idx_idx` (`personal_names_id`),
  CONSTRAINT `personal_names_idx` FOREIGN KEY (`personal_names_id`) REFERENCES `personal_names` (`personal_names_id`),
  CONSTRAINT `spellings_idx` FOREIGN KEY (`spellings_id`) REFERENCES `spellings` (`spellings_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 9__  \nEach record in this table represents a possible reading of a spelling, differing from the preferred reading specified in the `personal_names_id`   ';

-- Dumping data for table www10000ver6.alternative_readings: ~623 rows (approximately)

-- Dumping structure for table www10000ver6.attestations
CREATE TABLE IF NOT EXISTS `attestations` (
  `attestations_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `inscriptions_id` int(11) DEFAULT NULL,
  `gender` char(1) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Gender of the attested person ("m", "f", "?" *gender unknown*, or "a" *for animals*)',
  `title_string` text CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated title string in lowercase Unicode as preserved in the inscription, separated by semicolons',
  `title_string_sort` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the `title_string` column',
  `title_string_search` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the `title_string` column',
  `personal_name` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated personal name or combination of names in lowercase Unicode as preserved in the inscription, double names separated by / ',
  `personal_name_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the `personal_name` column',
  `personal_name_search` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the `personal_name` column',
  `status` char(6) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Status of the person on the monument ("owner" or "")',
  `location` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The place in the inscription where the person is mentioned (register, line number according to the standard publication or other relevant indications)| Data stored in the <http://lawd.info/ontology/Citation> class',
  `epithet` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'An epithet (Beiwort) characterizing the age or the gender of the person',
  `representation` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Whether the person is represented by a human figure',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the attestation',
  PRIMARY KEY (`attestations_id`),
  KEY `key-attestations-inscriptions_idx` (`inscriptions_id`),
  KEY `personal_name` (`personal_name`),
  KEY `inscription-location` (`inscriptions_id`,`location`),
  KEY `personal_name_sort_idx` (`personal_name_sort`),
  KEY `gender` (`gender`),
  KEY `title_string_search` (`title_string_search`(191)),
  KEY `personal_name_search` (`personal_name_search`),
  KEY `title_string` (`title_string`(191)),
  KEY `title_string_sort_idx` (`title_string_sort`(191)),
  CONSTRAINT `key-attestations-inscriptions` FOREIGN KEY (`inscriptions_id`) REFERENCES `inscriptions` (`inscriptions_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 8__  \nach record in this table represents an attestation of a person, of one or two personal names, and of a string of titles (if any) born by that person in an inscription.  \n*Equivalent classes: <http://lawd.info/ontology/NameAttestation>, <http://lawd.info/ontology/PersonAttestation>*  \n';

-- Dumping data for table www10000ver6.attestations: ~58.499 rows (approximately)
INSERT INTO `attestations` (`attestations_id`, `date_created`, `date_changed`, `inscriptions_id`, `gender`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `status`, `location`, `epithet`, `representation`, `note`) VALUES
	(67108878, '2021-08-14', '2022-01-12', 33554434, 'm', 'ḫtmw-bjtj; jmj-rꜣ ꜣḥwt', 'muhd ebub; bhb ja aldu', 'muhd ebub; bhb ja aldu', 'dd-tw', 'ww ud', 'ww ud', 'owner', NULL, NULL, 'human figure', NULL),
	(67108880, '2021-08-14', '2022-01-12', 33554434, 'f', 'jrjt-pꜥt', 'bjbu fcu', 'bjbu fcu', 'ḥꜣt-špswt', 'lau qfpdu', 'lau qfpdu', NULL, NULL, NULL, 'human figure', NULL),
	(67108882, '2021-08-14', '2022-01-12', 33554434, 'm', 'ḥrj ḫꜣwt n jmn', 'ljb madu i bhi', 'ljb madu i bhi', 'jb(⸗j)-jꜥ', 'be-b bc', 'beb bc', NULL, NULL, NULL, 'human figure', NULL),
	(67108886, '2021-08-14', '2022-01-12', 33554434, 'm', 'smsw hꜣjjt', 'phpd kabbu', 'phpd kabbu', 'jj-jb-r⸗f', 'bb be j-g', 'bb be jg', NULL, NULL, NULL, 'human figure', NULL),
	(67108888, '2021-08-14', '2022-01-12', 33554434, 'm', 'ꜣṯw ꜥꜣ n njwt', 'avd ca i ibdu', 'avd ca i ibdu', 'nfr-ḥtp', 'igj luf', 'igj luf', NULL, NULL, NULL, 'human figure', NULL),
	(67108890, '2021-08-14', '2022-01-12', 33554434, 'm', 'jmj-ḫt; sꜣ-prw', 'bhb mu; pa fjd', 'bhb mu; pa fjd', 'ḥꜣ-ꜥnḫ⸗f', 'la cim-g', 'la cimg', NULL, NULL, NULL, 'human figure', NULL),
	(67108892, '2021-08-14', '2022-01-12', 33554434, 'm', 'jmj-ḫt; sꜣ-prw', 'bhb mu; pa fjd', 'bhb mu; pa fjd', 'bw-r(ḫ)⸗f', 'ed jm-g', 'ed jmg', NULL, NULL, NULL, 'human figure', NULL),
	(67109681, '2021-08-14', '2022-01-12', 33554434, 'f', 'nbt pr', 'ieu fj', 'ieu fj', 'ṯnt-jb⸗j', 'viu be-b', 'viu beb', NULL, NULL, NULL, 'not represented', NULL);
INSERT INTO `attestations` (`attestations_id`, `date_created`, `date_changed`, `inscriptions_id`, `gender`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `status`, `location`, `epithet`, `representation`, `note`) VALUES
	(67117854, '2021-08-14', '2022-01-12', 33554439, 'm', 'jrj-pꜥt; ḥꜣtj-ꜥ; ḫtmw-bjtj; smr-wꜥtj; smr-wꜥtj n mrwt; ḥrj-sštꜣ m rꜣw-prw; jmj-rꜣ kꜣt nbt (nt) nsw; jmj-rꜣ ꜥbw wḥmw šwt nšmwt; jmj-rꜣ gs-pr; jdnw n jmj-rꜣ ḫtmt', 'bjb fcu; laub c; muhd ebub; phj dcub; phj dcub i hjdu; ljb pqua h jad fjd; bhb ja sau ieu iu ipd; bhb ja ced dlhd qdu iqhdu; bhb ja tp fj; bwid i bhb ja muhu', 'bjb fcu; laub c; muhd ebub; phj dcub; phj dcub i hjdu; ljb pqua h jad fjd; bhb ja sau ieu iu ipd; bhb ja ced dlhd qdu iqhdu; bhb ja tp fj; bwid i bhb ja muhu', 'sḥtp-jb-rꜥ', 'pluf be jc', 'pluf be jc', 'owner', NULL, NULL, 'human figure', NULL),
	(67120340, '2021-08-14', '2022-01-12', 33554439, 'f', NULL, NULL, NULL, 'ddt-mwt', 'wwu hdu', 'wwu hdu', NULL, NULL, NULL, 'not represented', NULL);
INSERT INTO `attestations` (`attestations_id`, `date_created`, `date_changed`, `inscriptions_id`, `gender`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `status`, `location`, `epithet`, `representation`, `note`) VALUES
	(67133029, '2018-09-14', '2022-01-12', 33557079, 'f', NULL, NULL, NULL, 'nnj', 'iib', 'iib', NULL, NULL, NULL, 'not represented', NULL),
	(67133031, '2018-09-14', '2022-01-12', 33557079, 'm', NULL, NULL, NULL, 'ḫwjj', 'mdbb', 'mdbb', 'owner', NULL, NULL, 'not represented', NULL);
INSERT INTO `attestations` (`attestations_id`, `date_created`, `date_changed`, `inscriptions_id`, `gender`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `status`, `location`, `epithet`, `representation`, `note`) VALUES
	(67171516, '2024-08-16', '2024-08-16', 33556425, 'm', NULL, NULL, NULL, 'ḥr-ḏḥwtj', 'lj xldub', 'lj xldub', 'owner', NULL, NULL, 'human figure', NULL);
INSERT INTO `attestations` (`attestations_id`, `date_created`, `date_changed`, `inscriptions_id`, `gender`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `status`, `location`, `epithet`, `representation`, `note`) VALUES
	(67180221, '2024-08-16', '2024-08-16', 33556425, 'm', 'sš', 'pq', 'pq', 'ḫꜥ', 'mc', 'mc', 'patron', NULL, NULL, 'human figure', NULL);

-- Dumping structure for table www10000ver6.biblio_refs
CREATE TABLE IF NOT EXISTS `biblio_refs` (
  `biblio_refs_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `reference_type` char(190) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The type of the reference',
  `order_value` int(11) DEFAULT NULL COMMENT 'Temporary field with the `reference_type` converted to a number for sorting purposes',
  `source_id` int(11) DEFAULT NULL COMMENT 'The ID of the referring publication in the table `publications` ',
  `source_url` varchar(4000) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'URL for online sources that cannot be cited using the author-year system',
  `source_title` varchar(4000) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Reference to an offline source that cannot be cited using the author-year system (an archival document, an offline museum database, etc.; this also includes the references to the Topographical Bibliography to keep references to published and unpublished TopBib entries in one place) or the title of the online source referred to in `source_url` ',
  `accessed_on` datetime DEFAULT NULL COMMENT 'The date when the online or offline source that cannot be cited using the author-year system was accessed',
  `object_id` int(11) DEFAULT NULL COMMENT 'The ID of the referred entity in any of the tables that can be referred to (`inscriptions`, `find_groups`, `workshops`, `persons_att`, `persons`, `titles`, `personal_names`, `name_types`) ',
  `pages` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Pages, figures, plates, catalogue numbers, database ID where the entity is referred to in the source',
  `pages_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Natural sort value of `pages`',
  `note` varchar(4000) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Note related to the reference (for example, mistakes in the publication) ',
  PRIMARY KEY (`biblio_refs_id`),
  KEY `source_id_idx` (`source_id`),
  KEY `order` (`order_value`),
  KEY `pages_sort` (`pages_sort`),
  KEY `object_id_idx` (`object_id`),
  KEY `source_url_idx` (`source_url`(768)),
  KEY `source_title_idx` (`source_title`(768)),
  CONSTRAINT `key-biblio_refs-publications` FOREIGN KEY (`source_id`) REFERENCES `publications` (`publications_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 7__  \nEach record in this table describes a reference from a publication (if the `source_id` field is not empty), a webpage (if the `source_url` field is not empty), or an offline source that cannot be cited using the author-date system to an entity (an inscribed object, a person''s dossier, \na workshop, an archaeological find group, a personal name, a title, or a criterion).   \n*Equivalent property: <http://www.cidoc-crm.org/cidoc-crm/P70i_is_documented_in>*  ';

-- Dumping data for table www10000ver6.biblio_refs: ~61.154 rows (approximately)
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58720258, '2021-08-14', '2021-08-14', 'bp', 19, 16780591, NULL, NULL, NULL, 33554434, NULL, NULL, NULL),
	(58720268, '2021-08-14', '2021-08-14', 'bp', 19, 16780632, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58720269, '2021-08-14', '2021-08-14', 'bp, s', 19, 16779939, NULL, NULL, NULL, 33554439, NULL, NULL, 'side verso'),
	(58721705, '2021-08-14', '2021-08-14', 't (i)', 89, 16781939, NULL, NULL, NULL, 33554439, '898-899 (27)', '0000898-0000899 (0000027)', NULL),
	(58721706, '2021-08-14', '2021-08-14', 'm', 109, 16779950, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58721708, '2021-08-14', '2021-08-14', 'm', 109, 16782335, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58721712, '2021-08-14', '2021-08-14', 'm', 109, 16782339, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58722238, '2021-08-14', '2021-08-14', 'm', 109, 16781937, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58726641, '2024-08-16', '2024-08-16', 'h', 39, 16780516, NULL, NULL, NULL, 33556425, '332 (20705)', '0000332 (0020705)', NULL),
	(58727261, '2021-08-14', '2021-08-14', 'bp', 19, 16783383, NULL, NULL, NULL, 33554434, NULL, NULL, NULL),
	(58727385, '2018-09-14', '2018-09-14', 'h, bp', 19, 16782596, NULL, NULL, NULL, 33557079, '20, 35 (19), pl. XIX.3', '0000020, 0000035 (0000019), pl. XIX.0000003', NULL),
	(58728200, '2018-09-14', '2018-09-14', 'bp', 19, 16789095, NULL, NULL, NULL, 33557079, '18', '0000018', NULL),
	(58728716, '2021-08-14', '2021-08-14', 't', 89, 16778750, NULL, NULL, NULL, 33554434, NULL, NULL, NULL),
	(58730430, '2021-08-14', '2021-08-14', 'm', 109, 16790807, NULL, NULL, NULL, 33554439, NULL, NULL, NULL),
	(58730739, '2021-08-14', '2021-08-14', 'bp (inscription illegible)', 59, 16789904, NULL, NULL, NULL, 33554439, 'pl. 5', 'pl. 0000005', NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58732598, '2018-09-14', '2018-09-14', 't, bp', 19, 16790515, NULL, NULL, NULL, 33557079, 'no. 39, pl. 22a', 'no. 0000039, pl. 0000022a', NULL),
	(58733014, '2021-08-14', '2021-08-14', 'h, t', 39, 16792883, NULL, NULL, NULL, 33554439, 'no. 66', 'no. 0000066', NULL),
	(58734402, '2021-08-14', '2021-08-14', 'm', 109, 16791032, NULL, NULL, NULL, 33557887, '20', '0000020', NULL),
	(58734562, '2021-08-14', '2021-08-14', 't (i)', 89, 16792678, NULL, NULL, NULL, 33554439, 'MK.77', 'MK.0000077', NULL),
	(58734691, '2021-08-14', '2021-08-14', 'h', 39, 16780516, NULL, NULL, NULL, 33554439, '145-150 (20538)', '0000145-0000150 (0020538)', NULL),
	(58735210, '2021-08-14', '2021-08-14', 'm', 109, 16793969, NULL, NULL, NULL, 33554434, 'no. 37', 'no. 0000037', NULL),
	(58735612, '2021-08-14', '2021-08-14', 'bp', 19, 16780567, NULL, NULL, NULL, 33554439, 'pl. XL (20538)', 'pl. XL (0020538)', NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58748209, '2021-08-14', '2021-08-14', 'h (i)', 79, 16780486, NULL, NULL, NULL, 33554439, 'no. 670', 'no. 0000670', NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58751477, '2024-08-16', '2024-08-16', NULL, 119, 16784382, NULL, NULL, NULL, 33556425, 'no. 81', 'no. 0000081', NULL),
	(58755810, '2021-08-14', '2021-08-14', 'bp (rt)', 20, NULL, 'http://arachne.uni-koeln.de/item/objekt/134326', NULL, '2020-09-19 16:20:47', 33554439, NULL, NULL, NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58762523, '2021-08-14', '2021-08-14', 'm', 109, 16790850, NULL, NULL, NULL, 33557887, '126-128', '0000126-0000128', NULL),
	(58762524, '2021-08-14', '2021-08-14', 'm', 109, 16790475, NULL, NULL, NULL, 33557887, '573', '0000573', NULL),
	(58764322, '2021-08-14', '2021-08-14', 'cp', 10, NULL, 'https://collections.louvre.fr/ark:/53355/cl010022019', 'online catalogue', '2021-04-01 12:58:40', 33554434, NULL, NULL, NULL),
	(58764353, '2021-08-14', '2021-08-14', 'cp', 10, NULL, 'https://collections.louvre.fr/ark:/53355/cl010025372', 'online catalogue', '2021-04-01 13:15:15', 33557079, NULL, NULL, NULL),
	(58765956, '2021-08-14', '2021-08-14', 's', 29, 16780649, NULL, NULL, NULL, 33554439, 'pl. 24-26', 'pl. 0000024-0000026', NULL),
	(58766333, '2021-08-14', '2021-08-14', 't, h (names)', 89, 16784725, NULL, NULL, NULL, 33557079, '110 (26)', '0000110 (0000026)', NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58767875, '2021-08-14', '2021-08-14', 't', 89, 16778465, NULL, NULL, NULL, 33554439, '125-129', '0000125-0000129', NULL),
	(58775466, '2022-01-12', '2022-01-12', 'h (i)', 79, 16782207, NULL, NULL, NULL, 33554439, '68-70 (13)', '0000068-0000070 (0000013)', NULL),
	(58775733, '2024-08-16', '2024-08-16', 'bp', 20, NULL, NULL, 'O. D. Berlev Archive, St. Petersburg', NULL, 33556425, NULL, NULL, NULL);
INSERT INTO `biblio_refs` (`biblio_refs_id`, `date_created`, `date_changed`, `reference_type`, `order_value`, `source_id`, `source_url`, `source_title`, `accessed_on`, `object_id`, `pages`, `pages_sort`, `note`) VALUES
	(58793144, '2024-08-16', '2024-08-16', 'bp', 19, 16809058, NULL, NULL, NULL, 33554434, '123 fig. 4', '0000123 fig. 0000004', NULL),
	(58797909, '2025-07-04', '2025-07-04', 'cp, h, t', 9, 16812265, NULL, NULL, NULL, 33554434, 'doc. 108', 'doc. 0000108', NULL);

-- Dumping structure for function www10000ver6.biblio_refs_order
DELIMITER //
CREATE FUNCTION `biblio_refs_order`(`reference_type` VARCHAR(191),
	`source_id` INT
) RETURNS int(11)
    DETERMINISTIC
BEGIN
 DECLARE res INT;

    IF (reference_type LIKE "cp%" OR reference_type LIKE "% cp,%" OR reference_type LIKE "% cp") AND NOT reference_type LIKE "%cp (i)%" AND NOT reference_type LIKE "%illegible%"  THEN SET res = 10;
    ELSEIF  (reference_type LIKE "bp%" OR reference_type LIKE "% bp,%" OR reference_type LIKE "% bp") AND NOT reference_type LIKE "%bp (i)%" AND NOT reference_type LIKE "%illegible%"  THEN SET res = 20;
    ELSEIF  (reference_type LIKE "s%" OR reference_type LIKE "% s,%" OR reference_type LIKE "% s") AND NOT reference_type LIKE "%s (i)%"  THEN SET res = 30;
    ELSEIF  (reference_type LIKE "h%" OR reference_type LIKE "% h,%" OR reference_type LIKE "% h") AND NOT reference_type LIKE "%h (i)%"  THEN SET res = 40;   
    ELSEIF reference_type LIKE "%cp (i)%" OR  (reference_type LIKE "cp%" OR reference_type LIKE "% cp,%" OR reference_type LIKE "% cp")  THEN SET res = 50;   
    ELSEIF reference_type LIKE "%bp (i)%" OR (reference_type LIKE "bp%" OR reference_type LIKE "% bp,%" OR reference_type LIKE "% bp")  THEN SET res = 60;   
    ELSEIF reference_type LIKE "%s (i)%" THEN SET res = 70;       
    ELSEIF reference_type LIKE "%h (i)%" THEN SET res = 80;       
    ELSEIF(reference_type LIKE "t%" OR reference_type LIKE "% t,%" OR reference_type LIKE "% t") THEN SET res = 90;       
    ELSEIF(reference_type LIKE "d%" OR reference_type LIKE "% d,%" OR reference_type LIKE "% d") THEN SET res = 100;           
    ELSEIF(reference_type LIKE "m%" OR reference_type LIKE "% m,%" OR reference_type LIKE "% m") THEN SET res = 110;              
    ELSE SET res = 120;
    END IF;
 IF (reference_type LIKE "%back%") THEN SET res = res - 2; 
 END IF;
 IF (reference_type LIKE "%side%") THEN SET res = res - 4; 
   END IF;
    IF (source_id >0 ) THEN SET res = res - 1; 
      END IF;
   
    RETURN res;

RETURN 0;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.bonds
CREATE TABLE IF NOT EXISTS `bonds` (
  `bonds_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `subject_id` int(11) DEFAULT NULL COMMENT '`attestations_id` of the record in `attestations` corresponding to the subject of the statement (the person whose name stands in apposition to the phrase expressing the bond or the antecedent of the relative form)',
  `predicate` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the bond type in the bond thesaurus (thesaurus 11), *based on a subset of the elements of [SNAP:DRGN Bond class](http://snapdrgn.net/ontology); example: SonOf*',
  `wording` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Transliterated exact expression of the bond in lowercase Unicode as attested in the inscription; *example: sꜣ⸗f*',
  `object_id` int(11) DEFAULT NULL COMMENT '`attestations_id` of the record in `attestations` corresponding to the object of the statement (usually the person referred to in the wording by the suffix pronoun or introduced as the agent of a relative form )',
  PRIMARY KEY (`bonds_id`),
  KEY `attestations_subject_idx` (`subject_id`),
  KEY `attestations_object_idx` (`object_id`),
  KEY `predicate_idx` (`predicate`),
  CONSTRAINT `attestations_object` FOREIGN KEY (`object_id`) REFERENCES `attestations` (`attestations_id`),
  CONSTRAINT `attestations_subject` FOREIGN KEY (`subject_id`) REFERENCES `attestations` (`attestations_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 24__  \nEach record represents a statement about a bond between two persons stated in inscriptions or representations (as in cases when the bond of matrimony between two persons is implied only by iconography) on an inscribed object.  \n*Equivalent class: <http://onto.snapdrgn.net/snap#Bond>*  ';

-- Dumping data for table www10000ver6.bonds: ~25.223 rows (approximately)
INSERT INTO `bonds` (`bonds_id`, `date_created`, `date_changed`, `subject_id`, `predicate`, `wording`, `object_id`) VALUES
	(201326594, '2021-08-14', '2021-08-14', 67108882, 'ChildOf', 'sꜢ⸗f', 67108878),
	(201326595, '2021-08-14', '2021-08-14', 67108886, 'ChildOf', 'sꜢ⸗f', 67108878),
	(201326596, '2021-08-14', '2021-08-14', 67108888, 'ChildOf', 'sꜢ⸗f', 67108878),
	(201326597, '2021-08-14', '2021-08-14', 67108890, 'ChildOf', 'sꜢ⸗f', 67108878),
	(201326598, '2021-08-14', '2021-08-14', 67108892, 'ChildOf', 'sꜢ⸗f', 67108878),
	(201328982, '2018-09-14', '2018-09-14', 67133031, 'ChildOf', 'sꜢ⸗s', 67133029),
	(201330472, '2021-08-14', '2021-08-14', 67108878, 'ChildOf', 'ms.n', 67109681),
	(201332493, '2021-08-14', '2021-08-14', 67117854, 'ChildOf', 'jr.n', 67120340),
	(201337667, '2021-08-14', '2021-08-14', 67108880, 'SpouseOf', 'ḥmt⸗f', 67108878);
INSERT INTO `bonds` (`bonds_id`, `date_created`, `date_changed`, `subject_id`, `predicate`, `wording`, `object_id`) VALUES
	(201351851, '2024-08-16', '2024-08-16', 67180221, 'SiblingOf', 'sꜣ n snt⸗f', 67171516);

-- Dumping structure for table www10000ver6.bond_wordings
CREATE TABLE IF NOT EXISTS `bond_wordings` (
  `bond_wordings_id` int(11) NOT NULL AUTO_INCREMENT,
  `wording` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `same_father` tinyint(1) DEFAULT NULL,
  `same_mother` tinyint(1) DEFAULT NULL,
  `subject_is_sibling_of_objects_father` tinyint(1) DEFAULT NULL,
  `subject_is_sibling_of_objects_mother` tinyint(1) DEFAULT NULL,
  PRIMARY KEY (`bond_wordings_id`)
) ENGINE=InnoDB AUTO_INCREMENT=14 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='The table classifies the bond wordings attested in Middle Kingdom sources by their implied family relations';

-- Dumping data for table www10000ver6.bond_wordings: ~0 rows (approximately)

-- Dumping structure for table www10000ver6.children_temp
CREATE TABLE IF NOT EXISTS `children_temp` (
  `child_id` int(11) NOT NULL,
  `parent_id` int(11) NOT NULL,
  PRIMARY KEY (`child_id`,`parent_id`),
  KEY `child_id` (`child_id`),
  KEY `parent_id` (`parent_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='A table generated by the children_temp_calc procedure that contains Child-Parent pairs from `attestations` and `persons`. ';

-- Dumping data for table www10000ver6.children_temp: ~23.321 rows (approximately)

-- Dumping structure for procedure www10000ver6.children_temp_calc
DELIMITER //
CREATE PROCEDURE `children_temp_calc`()
    MODIFIES SQL DATA
    COMMENT 'Adds Child-Parent pairs to children_temp;'
BEGIN

DELETE from children_temp;
INSERT INTO children_temp ( child_id, parent_id ) SELECT DISTINCT subject_id, object_id
FROM (attestations INNER JOIN bonds ON attestations.attestations_id = bonds.subject_id) INNER JOIN attestations AS attestations_1 ON bonds.object_id = attestations_1.attestations_id
WHERE predicate="ChildOf" AND EXISTS (SELECT * FROM children_temp WHERE child_id=subject_id AND parent_id=object_id ) = 0;
INSERT INTO children_temp ( child_id, parent_id ) SELECT DISTINCT object_id, subject_id
FROM (attestations INNER JOIN bonds ON attestations.attestations_id = bonds.subject_id) INNER JOIN attestations AS attestations_1 ON bonds.object_id = attestations_1.attestations_id
WHERE predicate="ParentOf" AND EXISTS (SELECT * FROM children_temp WHERE child_id=object_id AND parent_id=subject_id ) = 0;

INSERT INTO children_temp ( child_id, parent_id ) SELECT DISTINCT subject_id, object_id
FROM persons_bonds
WHERE predicate="ChildOf" AND EXISTS (SELECT * FROM children_temp WHERE child_id=subject_id AND parent_id=object_id ) = 0;
INSERT INTO children_temp ( child_id, parent_id ) SELECT DISTINCT object_id, subject_id
FROM persons_bonds
WHERE predicate="ParentOf" AND EXISTS (SELECT * FROM children_temp WHERE child_id=object_id AND parent_id=subject_id ) = 0;


INSERT INTO children_temp ( child_id, parent_id )
SELECT bonds.subject_id, attestations_2.attestations_id
FROM bond_wordings INNER JOIN ((((attestations INNER JOIN bonds ON attestations.attestations_id = bonds.subject_id) INNER JOIN attestations AS attestations_1 ON bonds.object_id = attestations_1.attestations_id) INNER JOIN children_temp ON attestations_1.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id) ON bond_wordings.wording = bonds.wording
WHERE  bond_wordings.same_father<>0 AND attestations_2.gender="m" AND EXISTS (SELECT * FROM children_temp WHERE child_id=bonds.subject_id AND parent_id=attestations_2.attestations_id ) = 0;

INSERT INTO children_temp ( child_id, parent_id )
SELECT bonds.subject_id, attestations_2.attestations_id
FROM bond_wordings INNER JOIN ((((attestations INNER JOIN bonds ON attestations.attestations_id = bonds.subject_id) INNER JOIN attestations AS attestations_1 ON bonds.object_id = attestations_1.attestations_id) INNER JOIN children_temp ON attestations_1.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id) ON bond_wordings.wording = bonds.wording
WHERE  bond_wordings.same_mother<>0 AND attestations_2.gender="f" AND EXISTS (SELECT * FROM children_temp WHERE child_id=bonds.subject_id AND parent_id=attestations_2.attestations_id ) = 0;

INSERT INTO children_temp ( child_id, parent_id )
SELECT bonds.subject_id, attestations_2.attestations_id
FROM bond_wordings INNER JOIN ((((attestations INNER JOIN bonds ON attestations.attestations_id = bonds.object_id) INNER JOIN attestations AS attestations_1 ON bonds.subject_id = attestations_1.attestations_id) INNER JOIN children_temp ON attestations_1.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id) ON bond_wordings.wording = bonds.wording
WHERE  bond_wordings.same_father<>0 AND attestations_2.gender="m" AND EXISTS (SELECT * FROM children_temp WHERE child_id=bonds.subject_id AND parent_id=attestations_2.attestations_id ) = 0;

INSERT INTO children_temp ( child_id, parent_id )
SELECT bonds.subject_id, attestations_2.attestations_id
FROM bond_wordings INNER JOIN ((((attestations INNER JOIN bonds ON attestations.attestations_id = bonds.object_id) INNER JOIN attestations AS attestations_1 ON bonds.subject_id = attestations_1.attestations_id) INNER JOIN children_temp ON attestations_1.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id) ON bond_wordings.wording = bonds.wording
WHERE  bond_wordings.same_mother<>0 AND attestations_2.gender="f" AND EXISTS (SELECT * FROM children_temp WHERE child_id=bonds.subject_id AND parent_id=attestations_2.attestations_id ) = 0;


INSERT INTO children_temp ( child_id, parent_id )
SELECT distinct children_temp.child_id, bonds.object_id
FROM children_temp INNER JOIN bonds ON children_temp.parent_id = bonds.subject_id
WHERE ((bonds.predicate)="SpouseOf")  
AND EXISTS(SELECT * FROM bonds AS bonds_2 WHERE predicate = "SpouseOf" AND ((bonds_2.subject_id = bonds.subject_id AND bonds_2.object_id <> bonds.object_id) OR (bonds_2.object_id = bonds.subject_id AND bonds_2.subject_id <> bonds.object_id ) OR (bonds_2.subject_id <> bonds.subject_id and bonds_2.object_id = bonds.object_id ) OR  (bonds_2.object_id <> bonds.subject_id and bonds_2.subject_id = bonds.object_id )))=0
AND EXISTS(SELECT * FROM children_temp as children_temp_1 WHERE children_temp_1.child_id=children_temp.child_id AND children_temp_1.parent_id=bonds.object_id ) = 0;

INSERT INTO children_temp ( child_id, parent_id )
SELECT distinct children_temp.child_id, bonds.subject_id
FROM children_temp INNER JOIN bonds ON children_temp.parent_id = bonds.object_id
WHERE ((bonds.predicate)="SpouseOf")  
AND EXISTS(SELECT * FROM bonds AS bonds_2 WHERE predicate = "SpouseOf" AND ((bonds_2.subject_id = bonds.subject_id AND bonds_2.object_id <> bonds.object_id) OR (bonds_2.object_id = bonds.subject_id AND bonds_2.subject_id <> bonds.object_id ) OR (bonds_2.subject_id <> bonds.subject_id and bonds_2.object_id = bonds.object_id ) OR  (bonds_2.object_id <> bonds.subject_id and bonds_2.subject_id = bonds.object_id )))=0
AND EXISTS(SELECT * FROM children_temp as children_temp_1 WHERE children_temp_1.child_id=children_temp.child_id AND children_temp_1.parent_id=bonds.subject_id ) = 0;

END//
DELIMITER ;

-- Dumping structure for table www10000ver6.collections
CREATE TABLE IF NOT EXISTS `collections` (
  `collections_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `full_name_en` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Official full name of the collection (in English)',
  `full_name_national_language` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Official full name of the collection (in the main regional or national language)',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Short title used in the database',
  `location` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Locality and country',
  `url` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Official website of the collection (main page)',
  `online_collection` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'URL of the online collection',
  `tm_coll_id` int(11) DEFAULT NULL COMMENT '[Trismegistos Collections](http://www.trismegistos.org/coll/index.php) ID',
  `thot_concept_id` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'URI of the collection in the [THOT Museums and private collections thesaurus](http://thot.philo.ulg.ac.be/concept/thot-6197)',
  `artefacts_url` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'URL of the collection page in the [Artefacts of Excavation](http://egyptartefacts.griffith.ox.ac.uk) database',
  PRIMARY KEY (`collections_id`),
  UNIQUE KEY `title_UNIQUE` (`title`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 26__  \nEach record in this table represents a modern collection containing inscribed objects identified by inventory numbers. \n\n';

-- Dumping data for table www10000ver6.collections: ~390 rows (approximately)
INSERT INTO `collections` (`collections_id`, `date_created`, `date_changed`, `full_name_en`, `full_name_national_language`, `title`, `location`, `url`, `online_collection`, `tm_coll_id`, `thot_concept_id`, `artefacts_url`) VALUES
	(218103840, '2018-09-14', '2024-08-16', 'The Egyptian Museum, Cairo', 'المتحف المصري', 'Cairo', 'Cairo', 'https://egyptianmuseumcairo.eg/', NULL, 73, 'thot-4044', 'http://egyptartefacts.griffith.ox.ac.uk/destinations/cairo-egyptian-museum'),
	(218103861, '2021-08-14', '2022-01-12', 'Guimet Museum, Paris', 'Musée Guimet', 'Guimet', 'Paris', 'https://www.guimet.fr/', NULL, 273, 'thot-4789', 'http://egyptartefacts.griffith.ox.ac.uk/destinations/paris-mus-e-guimet'),
	(218103887, '2018-09-14', '2021-08-14', 'The Louvre Museum, Paris', 'Miusée du Louvre', 'Louvre', 'Paris', 'http://www.louvre.fr/', 'https://collections.louvre.fr/', 274, 'thot-4786', 'http://egyptartefacts.griffith.ox.ac.uk/destinations/paris-mus-e-du-louvre');

-- Dumping structure for table www10000ver6.criteria
CREATE TABLE IF NOT EXISTS `criteria` (
  `criteria_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The short title of the criterion used throughout the database.',
  `criterion` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Short summary of the rule',
  `production_place` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place the criterion points to',
  `dating` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period the criterion points to in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  PRIMARY KEY (`criteria_id`),
  KEY `title` (`title`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 14__  \nThis is a supporting table containing criteria for establishing the date or the production place of inscribed objects.   \n*Note:* Bibliography is added through `biblio_refs`. The criteria are referred to in other records using the textual handles `@id-any-human-readable-handle` parsed by the online database.  ';

-- Dumping data for table www10000ver6.criteria: ~187 rows (approximately)

-- Dumping structure for table www10000ver6.dating_temp
CREATE TABLE IF NOT EXISTS `dating_temp` (
  `child_item_name` varchar(191) COLLATE utf8mb4_unicode_ci NOT NULL,
  `parent_item_name` varchar(191) COLLATE utf8mb4_unicode_ci NOT NULL,
  KEY `child_id` (`child_item_name`),
  KEY `parent_id` (`parent_item_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='This is a temporary table containing parent/child relations between the periods in the thesauri table.';

-- Dumping data for table www10000ver6.dating_temp: ~0 rows (approximately)

-- Dumping structure for table www10000ver6.find_groups
CREATE TABLE IF NOT EXISTS `find_groups` (
  `find_groups_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `site` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the find group is located',
  `site_area` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The part of the site where the find group is located',
  `exact_location` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'A detailed description of the find group location',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The title under which the find group is referred to in the database',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`Title` converted for natural sort',
  `find_group_type` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the find group type in the find_group_type thesaurus (thesaurus 7)',
  `architecture` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Relevant information on the substructure and the superstructure',
  `human_remains` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Relevant information on the deceased in the find group',
  `finds` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Relevant information on the finds other than inscribed objects',
  `disturbance` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the find group type in the disturbance thesaurus (thesaurus 8)',
  `dating` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period to which the find group can be dated in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `dating_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `dating`  ',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the find group',
  PRIMARY KEY (`find_groups_id`),
  KEY `site` (`site`),
  KEY `title` (`title`),
  KEY `dating` (`dating`),
  KEY `title_sort` (`title_sort`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 23__  \nEach record in this table represents an archaeological find group (such as a burial or a memorial chapel) where one or more inscribed objects were found. These data are supplementary and are entered only to the extent that it can be relevant for dating and grouping together inscribed objects.  ';

-- Dumping data for table www10000ver6.find_groups: ~699 rows (approximately)

-- Dumping structure for function www10000ver6.first_number_pos
DELIMITER //
CREATE FUNCTION `first_number_pos`(`instring` varchar(4000)
) RETURNS int(11)
    NO SQL
    DETERMINISTIC
    SQL SECURITY INVOKER
BEGIN
    DECLARE position int;
    DECLARE tmp_position int;
    SET position = 5000;
    SET tmp_position = LOCATE('0', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF; 
    SET tmp_position = LOCATE('1', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('2', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('3', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('4', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('5', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('6', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('7', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('8', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;
    SET tmp_position = LOCATE('9', instring); IF (tmp_position > 0 AND tmp_position < position) THEN SET position = tmp_position; END IF;

    IF (position = 5000) THEN RETURN 0; END IF;
    RETURN position;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.info
CREATE TABLE IF NOT EXISTS `info` (
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'The title of the entry',
  `text` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The HTML-formatted text of the entry',
  `sort_order` int(11) NOT NULL DEFAULT 0 COMMENT 'The value used for sorting entries on the start page',
  PRIMARY KEY (`title`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='The table contains the information pages accompanying the database.';

-- Dumping data for table www10000ver6.info: ~11 rows (approximately)

-- Dumping structure for table www10000ver6.inscriptions
CREATE TABLE IF NOT EXISTS `inscriptions` (
  `inscriptions_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The title under which the object is referred to in the database (short museum name and main inventory number for objects in the museums or the reference to the most relevant (usually first) publication for other objects)',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`Title` converted for natural sort',
  `tmtexts_id` int(11) DEFAULT NULL COMMENT 'The reference to the Trismegistos Texts database',
  `tla` int(11) DEFAULT NULL COMMENT 'The reference to the text in the Thesaurus Linguae Aegyptiae (http://aaew.bbaw.de/tla/servlet/TlaLogin) database',
  `text_content` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the text content type in the text_content thesaurus (thesaurus 3), *based on a subset of the [THOT Text content thesaurus](http://thot.philo.ulg.ac.be/concept/thot-18634)*',
  `script` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT ' The `item_name` of the script in the script thesaurus (thesaurus 4), *based on a subset of the [THOT Ancient Egyptian scripts thesaurus](http://thot.philo.ulg.ac.be/concept/thot-111)*',
  `origin` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the person(s) named in the inscription should have lived',
  `origin_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `origin`',
  `origin_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `origin` with relevant bibliographical references whenever possible',
  `inst_prov_temp` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Equals `installation_place` if defined; otherwise, `provenance` ',
  `inst_prov_temp_sort` int(11) DEFAULT NULL COMMENT 'Equals `installation_place_sort` if defined; otherwise, `provenance_sort` ',
  `orig_prod_temp` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Equals `origin` if defined; otherwise, `production_place` ',
  `orig_prod_temp_sort` int(11) DEFAULT NULL COMMENT 'Equals `origin_sort` if defined; otherwise, `production_place_sort` ',
  `region_temp` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Equals `orig_prod_temp` if defined; otherwise, `inst_prov_temp` ',
  `region_temp_sort` int(11) DEFAULT NULL COMMENT 'Equals `orig_prod_temp_sort` if defined; otherwise, `inst_prov_temp_sort`',
  `dating` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period to which the object can be dated in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `dating_sort_start` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_start` of the period to which the object can be dated in the dating thesaurus',
  `dating_sort_end` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_end` of the period to which the object can be dated in the dating thesaurus',
  `dating_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `dating`',
  `last_king_id` int(11) DEFAULT NULL COMMENT 'The `thesauri_id`  of the most recent king explicitly named on the object in the king thesaurus (thesaurus 6), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the object',
  PRIMARY KEY (`inscriptions_id`),
  KEY `title` (`title`),
  KEY `text_content` (`text_content`),
  KEY `origin` (`origin`),
  KEY `dating` (`dating`),
  KEY `last_king_id` (`last_king_id`),
  KEY `title_sort` (`title_sort`),
  KEY `origin_sort` (`origin_sort`),
  KEY `dating_sort` (`dating_sort_start`),
  KEY `inst_prov_temp_sort` (`inst_prov_temp_sort`),
  KEY `orig_prod_temp_sort` (`orig_prod_temp_sort`),
  KEY `region_temp_sort` (`region_temp_sort`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 4__  \nEach record in this table represents a physical object with an Egyptian inscription. This can be an object now located in a museum or a private collection or known from a publication, archival document, or sale catalogue (such as a stela, statue, offering table, coffin, seal, papyrus, etc.), a rock inscription, an inscribed tomb, or another structure. Objects originally belonging to the same structure that has a different type than the objects themselves (e. g., stelae originally installed in the same offering chapel) are considered different objects, but objects that are parts of an originally integral object of the same type, now decomposed, (e. g., two parts of the same statue, now stored in different museums) are considered the same object. ';

-- Dumping data for table www10000ver6.inscriptions: ~17.603 rows (approximately)
INSERT INTO `inscriptions` (`inscriptions_id`, `date_created`, `date_changed`, `title`, `title_sort`, `tmtexts_id`, `tla`, `text_content`, `script`, `origin`, `origin_sort`, `origin_note`, `inst_prov_temp`, `inst_prov_temp_sort`, `orig_prod_temp`, `orig_prod_temp_sort`, `region_temp`, `region_temp_sort`, `dating`, `dating_sort_start`, `dating_sort_end`, `dating_note`, `last_king_id`, `note`) VALUES
	(33554434, '2021-08-14', '2025-07-04', 'Louvre C 58', 'Louvre C 0000058', NULL, NULL, 'Formula htp-di-nsw.t', 'Hieroglyphs', 'Thebes', 2573, 'the title “master of the altar of Amun”', NULL, NULL, 'Thebes', 2573, 'Thebes', 2573, '13th Dyn.', 1301, 1369, '@117440523-Minhornakht; @117440513-Q2; @117440567-jackals; @117440533-S3-for-bjtj; @117440563-Ax-wsr-mAa-xrw; @117440564-TAw-nDm; @117440515-jrn-M-NUELE', NULL, NULL),
	(33554439, '2021-08-14', '2025-07-04', 'Cairo CG 20538', 'Cairo CG 0020538', NULL, NULL, 'Address to the living', 'Hieroglyphs', NULL, NULL, NULL, 'Abydos', 2618, NULL, NULL, 'Abydos', 2618, 'Amenemhat III nj-mꜣꜥt-rꜥ jmn-m-ḥꜣt', 1206, 1206, 'royal name', NULL, NULL),
	(33556425, '2024-08-16', '2025-07-04', 'Cairo CG 20705', 'Cairo CG 0020705', NULL, NULL, 'Formula htp-di-nsw.t', 'Hieroglyphs', NULL, NULL, NULL, 'Esna', 2529, NULL, NULL, 'Esna', 2529, '18th Dyn. before Amenhotep IV', 1801, 1809, NULL, NULL, NULL),
	(33557079, '2018-09-14', '2025-07-04', 'Louvre E 20908', 'Louvre E 0020908', NULL, NULL, 'Formula htp-di-nsw.t', 'Hieroglyphs', NULL, NULL, NULL, 'Edfu', 2497, NULL, NULL, 'Edfu', 2497, 'SIP or early 18th Dyn.', 1601, 1804, '@117440548-sw-dj-htp-t-p; @117440537-two-plural; @117440545-inscription-on-top; or early 12th Dyn.?', NULL, NULL),
	(33557887, '2021-08-14', '2025-07-04', 'TT 316', 'TT 0000316', NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'Deir el-Bahri', 2573, NULL, NULL, 'Deir el-Bahri', 2573, 'Neferhotep I - Sobekhotep IV', 1321, 1322, 'objects found in the tomb', NULL, NULL);

-- Dumping structure for table www10000ver6.inscriptions_workshops_xref
CREATE TABLE IF NOT EXISTS `inscriptions_workshops_xref` (
  `inscriptions_workshops_xref_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `workshops_id` int(11) DEFAULT NULL COMMENT 'ID of the workshop',
  `objects_id` int(11) DEFAULT NULL COMMENT 'ID of the inscription',
  `status` char(8) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Status of the link ("accepted", "weak", or "rejected")  ',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Note concerning the appurtenance of the inscribed object to the workshop',
  PRIMARY KEY (`inscriptions_workshops_xref_id`),
  KEY `inscriptions_workshops_xref_workshops_idx` (`workshops_id`),
  KEY `status` (`status`),
  KEY `inscriptions_workshops_xref_objects_idx` (`objects_id`),
  CONSTRAINT `inscriptions_workshops_xref_objects` FOREIGN KEY (`objects_id`) REFERENCES `objects` (`objects_id`) ON DELETE NO ACTION ON UPDATE NO ACTION,
  CONSTRAINT `inscriptions_workshops_xref_workshops` FOREIGN KEY (`workshops_id`) REFERENCES `workshops` (`workshops_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='An associative table for linking workshops to objects (assuming that contradictory opinions can be expressed in scholarly literature).';

-- Dumping data for table www10000ver6.inscriptions_workshops_xref: ~846 rows (approximately)

-- Dumping structure for function www10000ver6.invert_author_year
DELIMITER //
CREATE FUNCTION `invert_author_year`(`author_year` VARCHAR(190)
) RETURNS varchar(190) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    DETERMINISTIC
    COMMENT 'Inverts the order of the first and last names in author_year for sorting'
BEGIN
SET @autname = REPLACE(REPLACE(REPLACE(REPLACE(IF(substr(author_year, 1, 3)="el-", substr(author_year,4), author_year), " el-", " "), 'et al.', 'et al'), '. von ', '. von. '), '. de ', '. de. ');
IF @autname LIKE '%. %' THEN 
RETURN CONCAT(Substring_index(SUBSTRING_INDEX (@autname, SUBSTRING_INDEX(@autname, ' ', -1), 1), SUBSTRING_INDEX (@autname, SUBSTRING_INDEX(@autname, '. ', -1), 1), -1), SUBSTRING_INDEX (@autname, SUBSTRING_INDEX(@autname, '. ', -1), 1), SUBSTRING_INDEX(@autname, ' ', -1));
ELSE RETURN @autname ;
 END IF;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.inv_nos
CREATE TABLE IF NOT EXISTS `inv_nos` (
  `inv_nos_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `objects_id` int(11) DEFAULT NULL COMMENT 'ID of the inscribed object identified by the inventory number',
  `collections_id` int(11) DEFAULT NULL COMMENT 'ID of the museum',
  `inv_no` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Inventory number | <http://www.w3.org/2000/01/rdf-schema#label>',
  `inv_no_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`inv_no` converted for natural sort',
  `status` char(11) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Status of the inventory number ("main", "alternative", "obsolete", or "erroneous"). The only case when an object can have more than one main inventory numbers is when its pieces bear separate inventory numbers',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the inventory number',
  PRIMARY KEY (`inv_nos_id`),
  KEY `key-inv_nos-collections_idx` (`collections_id`),
  KEY `status` (`status`),
  KEY `inv_no_sort` (`inv_no_sort`),
  KEY `key-inv_nos-objects_idx` (`objects_id`),
  CONSTRAINT `key-inv_nos-collections` FOREIGN KEY (`collections_id`) REFERENCES `collections` (`collections_id`),
  CONSTRAINT `key-inv_nos-objects` FOREIGN KEY (`objects_id`) REFERENCES `objects` (`objects_id`) ON DELETE NO ACTION ON UPDATE NO ACTION
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 25__  \nEach record in this table represents an inventory number of an inscribed object in a museum or other modern collection.  \n*Equivalents: <http://www.cidoc-crm.org/cidoc-crm/P1_is_identified_by> property and <http://www.cidoc-crm.org/cidoc-crm/E42_Identifier> class*   ';

-- Dumping data for table www10000ver6.inv_nos: ~17.674 rows (approximately)
INSERT INTO `inv_nos` (`inv_nos_id`, `date_created`, `date_changed`, `objects_id`, `collections_id`, `inv_no`, `inv_no_sort`, `status`, `note`) VALUES
	(209715228, '2021-08-14', '2021-08-14', 83886087, 218103840, 'CG 20538', 'CG 0020538', 'main', NULL),
	(209715278, '2021-08-14', '2021-08-14', 83886082, 218103887, 'C 58', 'C 0000058', 'main', NULL),
	(209716953, '2024-08-16', '2024-08-16', 83888073, 218103840, 'CG 20705', 'CG 0020705', 'main', NULL),
	(209717359, '2018-09-14', '2018-09-14', 83888727, 218103887, 'E 20908', 'E 0020908', 'main', NULL);
INSERT INTO `inv_nos` (`inv_nos_id`, `date_created`, `date_changed`, `objects_id`, `collections_id`, `inv_no`, `inv_no_sort`, `status`, `note`) VALUES
	(209729270, '2021-08-14', '2021-08-14', 83886082, 218103887, 'N 212', 'N 0000212', 'alternative', NULL),
	(209738299, '2024-08-16', '2024-08-16', 83888727, 218103861, '3409', '0003409', 'obsolete', NULL);

-- Dumping structure for function www10000ver6.make_id
DELIMITER //
CREATE FUNCTION `make_id`(`table_id` INT,
	`record_id` INT


) RETURNS int(11)
    DETERMINISTIC
BEGIN
        IF table_id < 64 and table_id > 0  and IFNULL(record_id,0) <= 0x7FFFFF   THEN 
        RETURN (table_id << 23) + IFNULL(record_id,0);
        END IF;        
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.names_types_xref
CREATE TABLE IF NOT EXISTS `names_types_xref` (
  `names_types_xref_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `personal_names_id` int(11) DEFAULT NULL COMMENT 'ID of the personal name',
  `name_types_id` int(11) DEFAULT NULL COMMENT 'ID of the name type',
  PRIMARY KEY (`names_types_xref_id`),
  KEY `names_types_xref-personal_names_idx` (`personal_names_id`),
  KEY `names_types_xref-name_types_idx` (`name_types_id`),
  CONSTRAINT `names_types_xref-name_types` FOREIGN KEY (`name_types_id`) REFERENCES `name_types` (`name_types_id`),
  CONSTRAINT `names_types_xref-personal_names` FOREIGN KEY (`personal_names_id`) REFERENCES `personal_names` (`personal_names_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 31__  \nEach record in this table represents a correspondence between a personal name and a name pattern.  ';

-- Dumping data for table www10000ver6.names_types_xref: ~12.580 rows (approximately)

-- Dumping structure for table www10000ver6.name_types
CREATE TABLE IF NOT EXISTS `name_types` (
  `name_types_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `parent_id` int(11) DEFAULT NULL COMMENT 'ID of the parent name type',
  `title_raw` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'raw `title` with unfiltered # signs (see below)',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Transliterated personal name pattern in lowercase Unicode or the title of a name type',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'A sort value generated based on the previous field, where # triggers a change from normal text to unicode and back',
  `category` char(8) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The category of the name type ("semantic" or "formal")',
  `usage_area` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the region where the name type was predominantly used',
  `usage_area_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `usage_area`',
  `usage_area_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_area`',
  `usage_period` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period when the name type was predominantly used in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `usage_period_sort` int(11) DEFAULT NULL COMMENT 'The sort value of the period to which the name type can be dated ',
  `usage_period_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_period`',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the name type',
  PRIMARY KEY (`name_types_id`),
  UNIQUE KEY `title_UNIQUE` (`title`),
  KEY `name_types_parent_idx` (`parent_id`),
  KEY `title_sort` (`title_sort`),
  KEY `usage_area_idx` (`usage_area`),
  KEY `usage_area_sort_idx` (`usage_area_sort`),
  KEY `usage_period_idx` (`usage_period`),
  KEY `usage_period_sort_idx` (`usage_period_sort`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 30__  \nEach record in this table represents a type or a  pattern in Egyptian personal names.  ';

-- Dumping data for table www10000ver6.name_types: ~637 rows (approximately)

-- Dumping structure for table www10000ver6.name_types_temp
CREATE TABLE IF NOT EXISTS `name_types_temp` (
  `child_id` int(11) NOT NULL,
  `parent_id` int(11) NOT NULL,
  KEY `child_id` (`child_id`),
  KEY `parent_id` (`parent_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='This is a utility table containing parent/child relations between the name types in the name_types table.';

-- Dumping data for table www10000ver6.name_types_temp: ~2.318 rows (approximately)

-- Dumping structure for procedure www10000ver6.name_types_temp_calc
DELIMITER //
CREATE PROCEDURE `name_types_temp_calc`()
    MODIFIES SQL DATA
BEGIN
DECLARE count INT DEFAULT 0;
DELETE FROM name_types_temp;
INSERT IGNORE INTO name_types_temp ( child_id, parent_id ) SELECT name_types_id, name_types_id as expr1 FROM name_types;

   WHILE count < 20 DO
      INSERT IGNORE INTO name_types_temp ( child_id, parent_id ) SELECT name_types_temp.child_id, name_types.parent_id FROM name_types INNER JOIN name_types_temp ON name_types.name_types_id = name_types_temp.parent_id  WHERE not ISNULL(name_types.parent_id) AND name_types.parent_id<>0 AND  NOT EXISTS (
    SELECT child_id, parent_id  FROM name_types_temp AS name_types_temp1 WHERE name_types_temp1.child_id = name_types_temp.child_id AND name_types_temp1.parent_id = name_types.parent_id);
      
      SET count = count + 1;
   END WHILE;  

END//
DELIMITER ;

-- Dumping structure for function www10000ver6.natural_sort_format
DELIMITER //
CREATE FUNCTION `natural_sort_format`(`instring` varchar(4000),
	`numberLength` int,
	`sameOrderChars` char(50)

) RETURNS varchar(4000) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    NO SQL
    DETERMINISTIC
    SQL SECURITY INVOKER
BEGIN
    DECLARE sortString varchar(4000);
    DECLARE numStartIndex int;
    DECLARE numEndIndex int;
    DECLARE padLength int;
    DECLARE totalPadLength int;
    DECLARE i int;
    DECLARE sameOrderCharsLen int;

    SET totalPadLength = 0;
    SET instring = TRIM(instring);
    SET sortString = instring;
    SET numStartIndex = first_number_pos(instring);
    SET numEndIndex = 0;
    SET i = 1;
    SET sameOrderCharsLen = CHAR_LENGTH(sameOrderChars);

    WHILE (i <= sameOrderCharsLen) DO
        SET sortString = REPLACE(sortString, SUBSTRING(sameOrderChars, i, 1), ' ');
        SET i = i + 1;
    END WHILE;

    WHILE (numStartIndex <> 0) DO
        SET numStartIndex = numStartIndex + numEndIndex;
        SET numEndIndex = numStartIndex;

        WHILE (first_number_pos(SUBSTRING(instring, numEndIndex, 1)) = 1) DO
            SET numEndIndex = numEndIndex + 1;
        END WHILE;

        SET numEndIndex = numEndIndex - 1;

        SET padLength = numberLength - (numEndIndex + 1 - numStartIndex);

        IF padLength < 0 THEN
            SET padLength = 0;
        END IF;

        SET sortString = INSERT(sortString, numStartIndex + totalPadLength, 0, REPEAT('0', padLength));

        SET totalPadLength = totalPadLength + padLength;
        SET numStartIndex = first_number_pos(RIGHT(instring, CHAR_LENGTH(instring) - numEndIndex));
    END WHILE;

    RETURN sortString;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.objects
CREATE TABLE IF NOT EXISTS `objects` (
  `objects_id` int(11) NOT NULL COMMENT 'Unique record ID, primary key	',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published	',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The title under which the object is referred to in the database (short museum name and main inventory number for objects in the museums or the reference to the most relevant (usually first) publication for other objects)',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`Title` converted for natural sort',
  `topbib_id` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reference to the Topographical Bibliography or a list of such references divided by semicolons',
  `object_type` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the inscription type in the object_type thesaurus (thesaurus 1); *example: stela*',
  `object_subtype` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the inscription subtype in the object_subtype thesaurus (thesaurus 2); *example: block-statue*',
  `material` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the material type in the material  thesaurus (thesaurus 3), *based on a subset of the [THOT Material thesaurus](http://thot.philo.ulg.ac.be/concept/thot-6200)*',
  `length` int(11) DEFAULT NULL COMMENT 'Preserved length of the object (for scarabs) in mm.',
  `height` int(11) DEFAULT NULL COMMENT 'Preserved height of the object in mm.',
  `width` int(11) DEFAULT NULL COMMENT 'Preserved width of the object in mm.',
  `thickness` int(11) DEFAULT NULL COMMENT 'Preserved thickness of the object in mm.',
  `find_groups_id` int(11) DEFAULT NULL COMMENT 'The ID of the archaeological find_group to which the inscribed object belongs in the table `find_groups`',
  `provenance` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the object was found or purchased',
  `provenance_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `provenance`',
  `provenance_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Note related to the `provenance`',
  `installation_place` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the object should have been installed (when different from the provenance or when the provenance is unknown or unreliable, as in case of purchases)',
  `installation_place_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `installation_place`',
  `installation_place_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Note related to the `installation_place`',
  `production_place` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the object should have been produced',
  `production_place_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `production_place`',
  `production_place_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `production_place` with relevant bibliographical references whenever possible',
  PRIMARY KEY (`objects_id`) USING BTREE,
  KEY `title_sort` (`title_sort`),
  KEY `object_type` (`object_type`),
  KEY `object_subtype` (`object_subtype`),
  KEY `title` (`title`),
  KEY `material` (`material`),
  KEY `provenance` (`provenance`),
  KEY `provenance_sort` (`provenance_sort`),
  KEY `installation_place` (`installation_place`),
  KEY `installation_place_sort` (`installation_place_sort`),
  KEY `production_place` (`production_place`),
  KEY `production_place_sort` (`production_place_sort`),
  KEY `objects_find_groups` (`find_groups_id`),
  CONSTRAINT `objects_find_groups` FOREIGN KEY (`find_groups_id`) REFERENCES `find_groups` (`find_groups_id`) ON DELETE NO ACTION ON UPDATE NO ACTION
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 10__  \nEach record in this table represents a physical object with an Egyptian inscription. This can be an object now located in a museum or a private collection or known from a publication, archival document, or sale catalogue (such as a stela, statue, offering table, coffin, seal, papyrus, etc.), a rock inscription, an inscribed tomb, or another structure. Objects originally belonging to the same structure that has a different type than the objects themselves (e. g., stelae originally installed in the same offering chapel) are considered different objects, but objects that are parts of an originally integral object of the same type, now decomposed, (e. g., two parts of the same statue, now stored in different museums) are considered the same object.';

-- Dumping data for table www10000ver6.objects: ~21.232 rows (approximately)
INSERT INTO `objects` (`objects_id`, `date_created`, `date_changed`, `title`, `title_sort`, `topbib_id`, `object_type`, `object_subtype`, `material`, `length`, `height`, `width`, `thickness`, `find_groups_id`, `provenance`, `provenance_sort`, `provenance_note`, `installation_place`, `installation_place_sort`, `installation_place_note`, `production_place`, `production_place_sort`, `production_place_note`) VALUES
	(83886082, '2021-08-14', '2025-07-04', 'Louvre C 58', 'Louvre C 0000058', '803-037-660', 'Stela', 'Stela fragment', 'limestone', 0, 532, 345, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(83886087, '2021-08-14', '2021-08-14', 'Cairo CG 20538', 'Cairo CG 0020538', 'V, 45', 'Stela', 'Round-topped stela', 'limestone', NULL, 1230, 480, 240, 192938135, 'Abydos', 2618, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(83888073, '2024-08-16', '2024-08-16', 'Cairo CG 20705', 'Cairo CG 0020705', 'V, 167', 'Stela', 'Round-topped stela', 'limestone', NULL, 230, 200, 0, NULL, 'Esna', 2529, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(83888727, '2018-09-14', '2024-08-16', 'Louvre E 20908', 'Louvre E 0020908', 'V, 201', 'Stela', 'False door stela', 'limestone', 0, 420, 255, 75, NULL, 'Edfu', 2497, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(83889535, '2021-08-14', '2021-08-14', 'TT 316', 'TT 0000316', 'I, 390', 'Tomb', NULL, NULL, NULL, 0, 0, 0, 192938232, 'Deir el-Bahri', 2573, NULL, NULL, NULL, NULL, NULL, NULL, NULL);

-- Dumping structure for table www10000ver6.objects_inscriptions_xref
CREATE TABLE IF NOT EXISTS `objects_inscriptions_xref` (
  `objects_inscriptions_xref_id` int(11) NOT NULL COMMENT 'Unique record ID, primary key',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published	',
  `objects_id` int(11) NOT NULL COMMENT 'ID of the inscribed object, which carries an inscription',
  `inscriptions_id` int(11) NOT NULL COMMENT 'ID of the inscription, which is carried by an object',
  PRIMARY KEY (`objects_inscriptions_xref_id`),
  KEY `objects_id` (`objects_id`),
  KEY `inscriptions_id` (`inscriptions_id`),
  CONSTRAINT `FK_objects_inscriptions_xref_inscriptions` FOREIGN KEY (`inscriptions_id`) REFERENCES `inscriptions` (`inscriptions_id`) ON DELETE NO ACTION ON UPDATE NO ACTION,
  CONSTRAINT `objects` FOREIGN KEY (`objects_id`) REFERENCES `objects` (`objects_id`) ON DELETE NO ACTION ON UPDATE NO ACTION
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 12__  An associative table for linking inscribed objects with inscriptions they carry. Several inscribed objects may carry one an the same inscription as in the case of multiple impressions of the same seal or multiple funerary cones stamped with the same inscription. On the other side one and the same object can carry several inscriptions created in different periods.\r\n\r\n';

-- Dumping data for table www10000ver6.objects_inscriptions_xref: ~22.085 rows (approximately)
INSERT INTO `objects_inscriptions_xref` (`objects_inscriptions_xref_id`, `date_created`, `date_changed`, `objects_id`, `inscriptions_id`) VALUES
	(100663298, '2021-08-14', '2021-08-14', 83886082, 33554434),
	(100663303, '2021-08-14', '2021-08-14', 83886087, 33554439),
	(100665289, '2024-08-16', '2024-08-16', 83888073, 33556425),
	(100665943, '2018-09-14', '2018-09-14', 83888727, 33557079),
	(100666751, '2021-08-14', '2021-08-14', 83889535, 33557887);

-- Dumping structure for table www10000ver6.personal_names
CREATE TABLE IF NOT EXISTS `personal_names` (
  `personal_names_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `personal_name` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated personal name in lowercase Unicode | <http://lawd.info/ontology/primaryForm>',
  `personal_name_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the personal_name column',
  `personal_name_search` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the personal_name column',
  `translation_en` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'English translation of the name',
  `translation_de` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'German translation of the name',
  `gender` char(4) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Gender of persons bearing the name ("m", "f", "both", or "a" *for animals*)',
  `ranke` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding entries in Ranke, *Personennamen*, separated by semicolons',
  `ranke_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`ranke` converted for natural sort',
  `tla` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in the [Thesaurus Linguae Aegyptiae](http://aaew.bbaw.de/tla/servlet/TlaLogin), separated by semicolons',
  `scheele-schweitzer` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding entries in K. Scheele-Schweitzer, *Die Personennamen des Alten Reiches*, separated by semicolons',
  `agea` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding name numbers in the [AGÉA database](http://www.ifao.egnet.net/bases/agea/), separated by semicolons',
  `usage_area` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the region where the name was predominantly used',
  `usage_area_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `usage_area`',
  `usage_area_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_area`',
  `usage_period` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period when the name was predominantly used in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `usage_period_sort` int(11) DEFAULT NULL COMMENT 'The sort value of the period to which the name can be dated  ',
  `usage_period_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_period`',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the name',
  PRIMARY KEY (`personal_names_id`),
  KEY `ranke_sort` (`ranke_sort`),
  KEY `personal_name_sort` (`personal_name_sort`),
  KEY `personal_name_search` (`personal_name_search`),
  KEY `gender` (`gender`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 17__  \nEach record in this table represents an Egyptian name.  \n*Equivalent: entries in* H. Ranke, *Die ägyptischen Personennamen*  \n*Equivalent class: <http://lawd.info/ontology/PersonalName>*  ';

-- Dumping data for table www10000ver6.personal_names: ~7.711 rows (approximately)
INSERT INTO `personal_names` (`personal_names_id`, `date_created`, `date_changed`, `personal_name`, `personal_name_sort`, `personal_name_search`, `translation_en`, `translation_de`, `gender`, `ranke`, `ranke_sort`, `tla`, `scheele-schweitzer`, `agea`, `usage_area`, `usage_area_sort`, `usage_area_note`, `usage_period`, `usage_period_sort`, `usage_period_note`, `note`) VALUES
	(142606503, '2018-09-14', '2024-08-16', 'ḥꜣ.t-šps.w.t', 'la.u qfp.d.u', 'lau qfpdu', 'first among the splendid', NULL, 'f', 'I, 232.23; I, 147.21', 'I, 0000232.0000023; I, 0000147.0000021', '704492; 701862', NULL, NULL, NULL, NULL, NULL, 'late 12th - 18th Dynasty before Amenhotep IV', 3014, NULL, NULL),
	(142606665, '2018-09-14', '2025-07-04', 'nfr-ḥtp', 'igj luf', 'igj luf', 'the mercy (of a god) is fair / the merciful is fair / the divine offerings are beautiful', NULL, 'both', 'I, 198.14; I, 198.15', 'I, 0000198.0000014; I, 0000198.0000015', '450077; 703463', '1942', NULL, NULL, NULL, NULL, 'mid 12th - 18th Dynasty before Amenhotep IV', 3012, NULL, 'cf. @142609097'),
	(142606781, '2018-09-14', '2025-07-04', 'nnj', 'iib', 'iib', NULL, NULL, 'both', 'I, 204.17; I, 205.9; I, 205.8; I, 205.4; I, 205.26; I, 205.27; I, 205.6; I, 205.13; I, 205.14; I, 424.15', 'I, 0000204.0000017; I, 0000205.0000009; I, 0000205.0000008; I, 0000205.0000004; I, 0000205.0000026; I, 0000205.0000027; I, 0000205.0000006; I, 0000205.0000013; I, 0000205.0000014; I, 0000424', '703703; 703702; 400717; 703694; 703695; 703700; 400026; 703681; 710184; 703655', '2075', NULL, NULL, NULL, NULL, 'before Thutmose III', 2604, NULL, NULL),
	(142606810, '2018-09-14', '2025-07-04', 'sḥtp-jb-rꜥ', 'pluf be jc', 'pluf be jc', 'Sehetepibre (throne name of Amenemhat I)', NULL, 'both', 'I, 318.6', 'I, 0000318.0000006', '700287; 700288; 400688', NULL, NULL, NULL, NULL, NULL, '12th to early 13th Dyn. up to Neferhotep I', 2522, NULL, NULL),
	(142607015, '2018-09-14', '2022-01-12', 'ḫw.jj', 'md.bb', 'mdbb', 'protected', NULL, 'both', 'I, 267.12; I, 267.13; I, 266.2; II, 309.20; II, 310.13', 'I, 0000267.0000012; I, 0000267.0000013; I, 0000266.0000002; II, 0000309.0000020; II, 0000310.0000013', '450383; 400017; 713596; 705498; 713616', '2687; 2683', NULL, NULL, NULL, NULL, 'Middle Kingdom and Second Intermediate Period', 2813, NULL, 'cf. @142606843'),
	(142607035, '2021-08-14', '2022-01-12', 'jj-jb⸗j-r⸗f', 'bb be-b j-g', 'bb beb jg', 'my heart comes nonetheless', NULL, 'm', 'I, 8.13', 'I, 0000008.0000013', NULL, NULL, NULL, NULL, NULL, NULL, 'late 12th Dyn. - Neferhotep I', 2526, NULL, NULL),
	(142607084, '2018-09-14', '2021-08-14', 'bw-rḫ⸗f', 'ed jm-g', 'ed jmg', 'he is not known', NULL, 'm', 'I, 94.9; I, 94.8', 'I, 0000094.0000009; I, 0000094.0000008', '712017; 712016', NULL, NULL, NULL, NULL, NULL, '12th - 13th Dyn.', 2570, NULL, NULL),
	(142607262, '2018-09-14', '2024-08-16', 'dd-tw', 'ww ud', 'ww ud', NULL, NULL, 'both', 'I, 403.21', 'I, 0000403.0000021', '709618', NULL, NULL, NULL, NULL, NULL, '13th Dyn. - Thutmose III', 3107, NULL, NULL),
	(142607471, '2018-09-14', '2025-07-04', 'ḥꜣ-ꜥnḫ⸗f', 'la cim-g', 'la cimg', 'would that he lives', NULL, 'm', 'I, 232.2', 'I, 0000232.0000002', '704487', NULL, NULL, NULL, NULL, NULL, 'Late Middle Kingdom - Second Intermediate Period', 2914, NULL, NULL),
	(142607586, '2018-09-14', '2021-08-14', 'jb⸗j-jꜥ', 'be-b bc', 'beb bc', 'my heart is slaked', NULL, 'both', 'I, 19.4', 'I, 0000019.0000004', '703235', NULL, NULL, NULL, NULL, NULL, 'Late Middle Kingdom - Second Intermediate Period', 2914, NULL, NULL),
	(142607588, '2021-08-14', '2025-07-04', 'ṯn.t-jb⸗j', 'vi.u be-b', 'viu beb', NULL, NULL, 'f', 'I, 392.9; II, 331.16', 'I, 0000392.0000009; II, 0000331.0000016', '709265; 714223', NULL, NULL, NULL, NULL, NULL, '13th Dyn.', 2670, NULL, 'possibly a spelling variant of @142609783'),
	(142607655, '2018-09-14', '2021-08-14', 'dd.t-mw.t', 'ww.u hd.u', 'wwu hdu', 'given (fem.) by Mut', NULL, 'f', 'I, 403.11', 'I, 0000403.0000011', '709609', NULL, NULL, NULL, NULL, NULL, 'mid-12th Dynasty - Second Intermediate Period', 2912, NULL, NULL),
	(142610432, '2024-08-16', '2025-07-04', 'ḫꜥ', 'mc', 'mc', NULL, NULL, 'm', 'I, 263.7', 'I, 0000263.0000007', '600172', NULL, NULL, NULL, NULL, NULL, 'Second Intermediate Period and 18th Dynasty before Amenhotep IV', 3209, NULL, NULL);
INSERT INTO `personal_names` (`personal_names_id`, `date_created`, `date_changed`, `personal_name`, `personal_name_sort`, `personal_name_search`, `translation_en`, `translation_de`, `gender`, `ranke`, `ranke_sort`, `tla`, `scheele-schweitzer`, `agea`, `usage_area`, `usage_area_sort`, `usage_area_note`, `usage_period`, `usage_period_sort`, `usage_period_note`, `note`) VALUES
	(142611495, '2021-08-14', '2021-08-14', 'ḥr-ḏḥw.tj', 'lj xld.ub', 'lj xldub', 'Horus-Thoth', NULL, 'm', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);

-- Dumping structure for table www10000ver6.persons
CREATE TABLE IF NOT EXISTS `persons` (
  `persons_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `gender` char(1) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Gender of the person ("m", "f", "?" *gender unknown*, or "a" *for animals*)',
  `title` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The designation of the dossier referred to in the database such as the reference to the work where the dossier was first established; *example: "PD 599"*',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`title` converted for natural sort',
  `title_string` text CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated title string in lowercase Unicode as reconstructed from all available attestations, separated by semicolons',
  `title_string_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the `title_string` column',
  `title_string_search` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the `title_string` column',
  `personal_name` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated personal name or combination of names in lowercase Unicode as reconstructed from all available attestations, double names separated by /',
  `personal_name_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the `personal_name` column',
  `personal_name_search` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the `personal_name` column',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the person',
  `dating` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period to which the person can be dated in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)* ',
  `dating_sort_start` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_start` of the period to which the person can be dated in the dating thesaurus',
  `dating_sort_end` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_end` of the period to which the person can be dated in the dating thesaurus',
  `dating_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `dating`  ',
  `region` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the person''s suggested main place of activity',
  `region_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `region` ',
  `region_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT ' The reasoning behind the `region` ',
  PRIMARY KEY (`persons_id`),
  KEY `personal_name` (`personal_name`),
  KEY `personal_name_sort` (`personal_name_sort`),
  KEY `title_string_sort` (`title_string_sort`),
  KEY `title` (`title`(191)),
  KEY `title_sort` (`title_sort`),
  KEY `dating` (`dating`),
  KEY `region` (`region`),
  KEY `title_string_search` (`title_string_search`),
  KEY `personal_name_search` (`personal_name_search`),
  FULLTEXT KEY `title_string` (`title_string`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 27__  \nEach record in this table represents a dossier of a person attested in more than one inscription.  \n*Equivalent: entries in* D. Franke, *Personendaten aus dem Mittleren Reich (20.-16. Jahrhundert v. Chr.)*   \n*Equivalent class: <http://lawd.info/ontology/Person>*   \n';

-- Dumping data for table www10000ver6.persons: ~3.636 rows (approximately)
INSERT INTO `persons` (`persons_id`, `date_created`, `date_changed`, `gender`, `title`, `title_sort`, `title_string`, `title_string_sort`, `title_string_search`, `personal_name`, `personal_name_sort`, `personal_name_search`, `note`, `dating`, `dating_sort_start`, `dating_sort_end`, `dating_note`, `region`, `region_sort`, `region_note`) VALUES
	(226492730, '2021-08-14', '2022-01-12', 'm', 'PD 314', 'PD 0000314', 'ꜣṯw ꜥꜣ n njwt', 'avd ca i ibdu', 'avd ca i ibdu', 'nfr-ḥtp', 'igj luf', 'igj luf', NULL, NULL, NULL, NULL, NULL, 'Thebes', 2573, NULL),
	(226493108, '2021-08-14', '2021-08-14', 'm', 'PD 692', 'PD 0000692', 'jdnw n jmj-rꜣ ḫtmt', 'bwid i bhb ja muhu', 'bwid i bhb ja muhu', 'sḥtp-jb', 'pluf be', 'pluf be', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(226493185, '2021-08-14', '2022-01-12', 'm', 'PD 769', 'PD 0000769', 'ḫtmw-bjtj; jmj-rꜣ ꜣḥwt', 'muhd ebub; bhb ja aldu', 'muhd ebub; bhb ja aldu', 'dd-tw', 'ww ud', 'ww ud', NULL, '13th Dyn.', 1301, 1369, NULL, 'Thebes', 2573, NULL),
	(226493945, '2021-08-14', '2022-01-12', 'm', 'ḥrj ḫꜣwt n jmn jb⸗j-jꜥ', 'ḥrj ḫꜣwt n jmn jb⸗j-jꜥ', 'ḥrj ḫꜣwt n jmn', 'ljb madu i bhi', 'ljb madu i bhi', 'jb⸗j-jꜥ', 'be-b bc', 'beb bc', NULL, '13th Dyn.', 1301, 1369, NULL, 'Thebes', 2573, NULL),
	(226494301, '2021-08-14', '2022-01-12', 'f', 'DAEW 415', 'DAEW 0000415', 'nbt pr', 'ieu fj', 'ieu fj', 'ṯnt-jb', 'viu be', 'viu be', NULL, '13th Dyn.', 1301, 1369, NULL, 'Thebes', 2573, NULL);

-- Dumping structure for table www10000ver6.persons_attestations_xref
CREATE TABLE IF NOT EXISTS `persons_attestations_xref` (
  `persons_attestations_xref_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `attestations_id` int(11) DEFAULT NULL COMMENT 'ID of the attestation',
  `persons_id` int(11) DEFAULT NULL COMMENT 'ID of the person''s dossier',
  `reasoning` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of `item_name` values in the dossier_reasoning thesaurus (thesaurus 10) separated by semicolons; *example: "same name; related title; same mother''s name"*',
  `status` char(8) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Status of the statement ("accepted", "weak", or "rejected")  ',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the statement',
  PRIMARY KEY (`persons_attestations_xref_id`),
  KEY `persons_attestations_xref-attestations_idx` (`attestations_id`),
  KEY `d_idx` (`persons_id`),
  KEY `status` (`status`),
  CONSTRAINT `persons_attestations_xref-attestations` FOREIGN KEY (`attestations_id`) REFERENCES `attestations` (`attestations_id`),
  CONSTRAINT `persons_attestations_xref-persons` FOREIGN KEY (`persons_id`) REFERENCES `persons` (`persons_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 1__  \nEach record in this table represents a statement on the appurtenance of an attestation to a dossier.  \nEquvalent property: <http://lawd.info/ontology/hasAttestation>\n';

-- Dumping data for table www10000ver6.persons_attestations_xref: ~13.948 rows (approximately)
INSERT INTO `persons_attestations_xref` (`persons_attestations_xref_id`, `date_created`, `date_changed`, `attestations_id`, `persons_id`, `reasoning`, `status`, `note`) VALUES
	(8388608, '2021-08-14', '2021-08-14', 67108878, 226493185, 'name, title, and mother\'s name', 'accepted', NULL),
	(8388609, '2021-08-14', '2021-08-14', 67108882, 226493945, 'name, title, and father\'s name', 'accepted', NULL),
	(8389561, '2021-08-14', '2021-08-14', 67117854, 226493108, 'name and title', 'weak', NULL),
	(8392677, '2021-08-14', '2021-08-14', 67108888, 226492730, 'name and title', 'weak', NULL),
	(8393984, '2021-08-14', '2021-08-14', 67109681, 226494301, 'name, son\'s name and title', 'accepted', NULL);

-- Dumping structure for table www10000ver6.persons_bonds
CREATE TABLE IF NOT EXISTS `persons_bonds` (
  `persons_bonds_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `subject_id` int(11) DEFAULT NULL COMMENT ' `persons_id` of the record in `persons` corresponding to the subject of the statement ',
  `predicate` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the bond type in the bond thesaurus (thesaurus 11), *based on a subset of the elements of [SNAP:DRGN Bond class](http://snapdrgn.net/ontology); example: SonOf*',
  `object_id` int(11) DEFAULT NULL COMMENT '`persons_id` of the record in `persons` corresponding to the object of the statement',
  PRIMARY KEY (`persons_bonds_id`),
  KEY `persons_subject_idx` (`subject_id`),
  KEY `persons_object_idx` (`object_id`),
  CONSTRAINT `persons_object` FOREIGN KEY (`object_id`) REFERENCES `persons` (`persons_id`),
  CONSTRAINT `persons_subject` FOREIGN KEY (`subject_id`) REFERENCES `persons` (`persons_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 11__   \nEach record represents a statement about a bond between two personal dossiers reconstructed from more than one source.  \n*Equivalent class: <http://onto.snapdrgn.net/snap#Bond>*  ';

-- Dumping data for table www10000ver6.persons_bonds: ~1.715 rows (approximately)

-- Dumping structure for table www10000ver6.places
CREATE TABLE IF NOT EXISTS `places` (
  `places_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `place_name` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The short form of the name used in this database',
  `long_place_name` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The expanded form of the name used in this database',
  `relative_location` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` in the relative_location thesaurus (thesaurus 9), either "Eastern Desert", "Nile Valley", "Western Desert", or the "Levant"',
  `macro_region` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` in the `places` table corresponding to the larger region this place is a part of',
  `latitude` int(11) DEFAULT NULL COMMENT 'The latitude of the place (or of the central point of the region) in decimal degrees north of equator multiplied by 100. Thus 2572 stands for 25.72 N or 25° 43'' N. This value is used for sorting the places in a north to south or south to north order.',
  `wgs84_latitude` decimal(8,6) DEFAULT NULL COMMENT 'The latitude of the place (or of the central point of the region) in decimal degrees. This value is used for localizing places on a map',
  `wgs84_longitude` decimal(9,6) DEFAULT NULL COMMENT 'The longitude of the place (or of the central point of the region) in decimal degrees. This value is used for localizing places on a map ',
  `topbib_id` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The ID of the place name in the [Digital TopBib](http://topbib.griffith.ox.ac.uk) database; *examples: [501-180](http://topbib.griffith.ox.ac.uk//dtb.html?topbib=501-180) or [901-210-003](http://topbib.griffith.ox.ac.uk//dtb.html?topbib=901-210-003)*',
  `tm_geoid` int(11) DEFAULT NULL COMMENT 'The ID of the place in the Trismegistos Geo database; *example: [188](http://www.trismegistos.org/place/188)*',
  `pleiades_id` int(11) DEFAULT NULL COMMENT 'The ID of the place in [Pleiades](https://pleiades.stoa.org); *example: [688038](https://pleiades.stoa.org/places/688038)*',
  `artefacts_url` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The URL of the site page in the [Artefacts of Excavation](http://egyptartefacts.griffith.ox.ac.uk) database; *example: <http://egyptartefacts.griffith.ox.ac.uk/node/1149>*',
  `inscriptions_count_temp` int(11) DEFAULT 0 COMMENT 'Temporary field to store the number of associated inscriptions for display in the web interface',
  PRIMARY KEY (`places_id`),
  UNIQUE KEY `place_name_UNIQUE` (`place_name`),
  KEY `latitude` (`latitude`),
  KEY `relative_location` (`relative_location`),
  KEY `macro_region` (`macro_region`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 22__  \nEach record in this table represents the name of a place or a region associated with inscriptions catalogued in this database. One location can be listed in this table several times under different names (modern and ancient).  \n*Equivalent class: <http://lawd.info/ontology/PlaceName>*  ';

-- Dumping data for table www10000ver6.places: ~367 rows (approximately)
INSERT INTO `places` (`places_id`, `date_created`, `date_changed`, `place_name`, `long_place_name`, `relative_location`, `macro_region`, `latitude`, `wgs84_latitude`, `wgs84_longitude`, `topbib_id`, `tm_geoid`, `pleiades_id`, `artefacts_url`, `inscriptions_count_temp`) VALUES
	(184549377, '2018-09-14', '2025-07-04', 'Abydos', NULL, 'Nile Valley', 'SUE', 2618, 26.183332, 31.916668, '502', 34, NULL, 'http://egyptartefacts.griffith.ox.ac.uk/site/abydos', 1391),
	(184549378, '2018-09-14', '2025-07-04', 'Thebes', NULL, 'Nile Valley', 'SUE', 2573, 25.730000, 32.600000, '901-204-005', 576, NULL, 'http://egyptartefacts.griffith.ox.ac.uk/node/1185', 586),
	(184549382, '2018-09-14', '2024-08-16', 'Edfu', NULL, 'Nile Valley', 'SUE', 2497, 24.977315, 32.872469, '506-010', 269, NULL, NULL, 138),
	(184549393, '2018-09-14', '2025-07-04', 'Deir el-Bahri', NULL, 'Nile Valley', 'SUE', 2573, 25.738393, 32.606590, '120-050', 1341, NULL, 'http://egyptartefacts.griffith.ox.ac.uk/node/1074', 671),
	(184549396, '2018-09-14', '2024-08-16', 'Esna', NULL, 'Nile Valley', 'SUE', 2529, 25.293360, 32.554020, '504-050', 1227, 786059, NULL, 35);

-- Dumping structure for table www10000ver6.publications
CREATE TABLE IF NOT EXISTS `publications` (
  `publications_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `csl_json` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Bibliographical data in the [CSL-JSON](https://github.com/citation-style-language/schema/blob/master/csl-data.json) format',
  `author_year` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The author-year handle for referring',
  `author_year_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The author-year handle with the inverted order of the First and Last Name (for authors with coninciding surnames)',
  `year` int(11) DEFAULT NULL COMMENT 'Year of the publication for sorting purposes',
  `html_entry` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Precomposed bibliographical entry in the Chicago Manual of Style format (HTML)',
  `html_entry_truncated` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Precomposed bibliographical entry in the Chicago Manual of Style format (HTML) with trailing em-dashes when needed',
  `oeb_id` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The ID of the corresponding record in the [Online Egyptological Bibliography](http://oeb.griffith.ox.ac.uk/) (not available for all records)',
  `digital_identifier` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'URL or DOI of the publication',
  PRIMARY KEY (`publications_id`),
  UNIQUE KEY `author_year_UNIQUE` (`author_year`),
  KEY `author_year_sort` (`author_year_sort`),
  KEY `year` (`year`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 2__  \nEach record in this table describes a printed or online publication (a bibliographic entry). Here belongs everything published that can be cited using the author-year system.   \n*Equivalent class: <http://www.cidoc-crm.org/cidoc-crm/E31_document>*  \n*Note:* On the back end, CSL-JSON bibliographical descriptions are converted into HTML bibliographical entries using [citeproc-node](https://github.com/zotero/citeproc-node). When the data are converted to a machine-readable format, CSL-JSON entries can be converted to [BIBO, also known as Bibliontology](http://bibliographic-ontology.org/specification) RDF, using [Zotero translation server](https://github.com/zotero/translation-server).';

-- Dumping data for table www10000ver6.publications: ~5.051 rows (approximately)
INSERT INTO `publications` (`publications_id`, `date_created`, `date_changed`, `csl_json`, `author_year`, `author_year_sort`, `year`, `html_entry`, `html_entry_truncated`, `oeb_id`, `digital_identifier`) VALUES
	(16778465, '2021-08-14', '2021-08-14', '{"id": "16778465", "title": "Ancient Egyptian Literature. A Book of Readings", "type": "book", "author": [{"family": "Lichtheim", "given": "M."}],"volume": "1", "volume-title": "The Old and Middle Kingdoms", "issued": {"date-parts": [["1973"]]},"publisher-place": "Berkeley", "publisher": "University of California Press", "language": "en"}', 'Lichtheim 1973', 'Lichtheim 1973', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16778465">Lichtheim, M. 1973. <i>Ancient Egyptian Literature. A Book of Readings</i>. Vol. 1, <i>The Old and Middle Kingdoms</i>. Berkeley: University of California Press.</div>\n</div>', '<div class="csl-entry" id="16778465">Lichtheim, M. 1973. <i>Ancient Egyptian Literature. A Book of Readings</i>. Vol. 1, <i>The Old and Middle Kingdoms</i>. Berkeley: University of California Press.</div>', '0', NULL),
	(16778750, '2021-08-14', '2024-08-16', '{"id": "16778750", "title": "Памятники начальника пашен dd.tw", "type": "chapter", "author": [{"family": "Berlev", "given": "O. D."}],"container-title": "Ассириология и египтология. Сборник статей", "issued": {"date-parts": [["1964"]]},"page": "81 - 94", "publisher-place": "Leningrad", "publisher": "Издательство Ленинградского университета", "editor": [{"family": "Lipin", "given": "L. A."}],"language": "ru"}', 'Berlev 1964', 'Berlev 1964', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16778750">Berlev, O. D. 1964. “Памятники начальника пашен dd.tw.” In <i>Ассириология и египтология. Сборник статей</i>, edited by L. A. Lipin, 81–94. Leningrad: Издательство Ленинградского университета.</div>\n</div>', '<div class="csl-entry" id="16778750">———. 1964. “Памятники начальника пашен dd.tw.” In <i>Ассириология и египтология. Сборник статей</i>, edited by L. A. Lipin, 81–94. Leningrad: Издательство Ленинградского университета.</div>', '0', NULL),
	(16779939, '2021-08-14', '2022-01-12', '{"id": "16779939", "title": "The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (verso)", "type": "article-journal", "author": [{"family": "Kamal", "given": "M."}],"container-title": "Annales du Service des antiquités de l\'Égypte", "issued": {"date-parts": [["1940"]]},"volume": "40", "page": "209 - 229", "language": "en"}', 'M. Kamal 1940', 'Kamal M. 1940', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16779939">Kamal, M. 1940. “The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (verso).” <i>Annales du Service des antiquités de l’Égypte</i> 40: 209–29.</div>\n</div>', '<div class="csl-entry" id="16779939">———. 1940. “The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (verso).” <i>Annales du Service des antiquités de l’Égypte</i> 40: 209–29.</div>', '0', NULL),
	(16779950, '2021-08-14', '2021-08-14', '{"id": "16779950", "title": "The Stela of Hor in Context", "type": "article-journal", "author": [{"family": "Galán", "given": "J. M."}],"container-title": "Studien zur altägyptischen Kultur", "issued": {"date-parts": [["1994"]]},"volume": "21", "page": "65 - 79", "language": "en"}', 'Galán 1994', 'Galán 1994', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16779950">Galán, J. M. 1994. “The Stela of Hor in Context.” <i>Studien zur altägyptischen Kultur</i> 21: 65–79.</div>\n</div>', '<div class="csl-entry" id="16779950">Galán, J. M. 1994. “The Stela of Hor in Context.” <i>Studien zur altägyptischen Kultur</i> 21: 65–79.</div>', '0', NULL),
	(16780486, '2018-09-14', '2021-08-14', '{"id": "16780486", "title": "Catalogue général des monuments d\'Abydos découverts pendant les fouilles de cette ville", "type": "book", "author": [{"family": "Mariette", "given": "A."}],"issued": {"date-parts": [["1880"]]},"publisher-place": "Paris", "publisher": "Imprimerie nationale", "language": "fr"}', 'Mariette 1880b', 'Mariette 1880b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780486">Mariette, A. 1880. <i>Catalogue général des monuments d’Abydos découverts pendant les fouilles de cette ville</i>. Paris: Imprimerie nationale.</div>\n</div>', '<div class="csl-entry" id="16780486">———. 1880b. <i>Catalogue général des monuments d’Abydos découverts pendant les fouilles de cette ville</i>. Paris: Imprimerie nationale.</div>', '0', NULL),
	(16780516, '2018-09-14', '2021-08-14', '{"id": "16780516", "title": "Grab- und Denksteine des Mittleren Reiches im Museum von Kairo", "type": "book", "author": [{"family": "Lange", "given": "H. O."},{"family": "Schäfer", "given": "H."}],"volume": "2", "volume-title": "Text zu No. 20400 - 20780", "issued": {"date-parts": [["1908"]]},"publisher-place": "Berlin", "publisher": "Reichsdruckerei", "collection-title": "Catalogue général des antiquités égyptiennes du Musée du Caire","collection-number": "nos. 20001-20780","language": "de"}', 'H. O. Lange and Schäfer 1908', 'Lange and Schäfer H. O. 1908', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780516">Lange, H. O., and H. Schäfer. 1908. <i>Grab- und Denksteine des Mittleren Reiches im Museum von Kairo</i>. Vol. 2, <i>Text zu No. 20400 - 20780</i>. Catalogue général des antiquités égyptiennes du Musée du Caire, nos. 20001-20780. Berlin: Reichsdruckerei.</div>\n</div>', '<div class="csl-entry" id="16780516">———. 1908. <i>Grab- und Denksteine des Mittleren Reiches im Museum von Kairo</i>. Vol. 2, <i>Text zu No. 20400 - 20780</i>. Catalogue général des antiquités égyptiennes du Musée du Caire, nos. 20001-20780. Berlin: Reichsdruckerei.</div>', '0', NULL),
	(16780567, '2018-09-14', '2021-08-14', '{"id": "16780567", "title": "Grab- und Denksteine des Mittleren Reiches im Museum von Kairo", "type": "book", "author": [{"family": "Lange", "given": "H. O."},{"family": "Schäfer", "given": "H."}],"volume": "4", "volume-title": "Tafeln", "issued": {"date-parts": [["1902"]]},"publisher-place": "Berlin", "publisher": "Reichsdruckerei", "collection-title": "Catalogue général des antiquités égyptiennes du Musée du Caire","collection-number": "nos. 20001-20780","language": "de"}', 'H. O. Lange and Schäfer 1902b', 'Lange and Schäfer H. O. 1902b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780567">Lange, H. O., and H. Schäfer. 1902. <i>Grab- und Denksteine des Mittleren Reiches im Museum von Kairo</i>. Vol. 4, <i>Tafeln</i>. Catalogue général des antiquités égyptiennes du Musée du Caire, nos. 20001-20780. Berlin: Reichsdruckerei.</div>\n</div>', '<div class="csl-entry" id="16780567">———. 1902b. <i>Grab- und Denksteine des Mittleren Reiches im Museum von Kairo</i>. Vol. 4, <i>Tafeln</i>. Catalogue général des antiquités égyptiennes du Musée du Caire, nos. 20001-20780. Berlin: Reichsdruckerei.</div>', '0', NULL),
	(16780591, '2021-08-14', '2021-08-14', '{"id": "16780591", "title": "Eine Stele des Mittleren Reiches im Louvre", "type": "article-journal", "author": [{"family": "Awad", "given": "K. A. H."}],"container-title": "Göttinger Miszellen. Beiträge zur ägyptologischen Diskussion", "issued": {"date-parts": [["2003"]]},"volume": "197", "page": "43 - 48", "language": "de"}', 'Awad 2003', 'Awad 2003', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780591">Awad, K. A. H. 2003. “Eine Stele des Mittleren Reiches im Louvre.” <i>Göttinger Miszellen. Beiträge zur ägyptologischen Diskussion</i> 197: 43–48.</div>\n</div>', '<div class="csl-entry" id="16780591">Awad, K. A. H. 2003. “Eine Stele des Mittleren Reiches im Louvre.” <i>Göttinger Miszellen. Beiträge zur ägyptologischen Diskussion</i> 197: 43–48.</div>', '0', NULL),
	(16780632, '2021-08-14', '2022-01-12', '{"id": "16780632", "title": "The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (recto)", "type": "article-journal", "author": [{"family": "Kamal", "given": "M."}],"container-title": "Annales du Service des antiquités de l\'Égypte", "issued": {"date-parts": [["1938"]]},"volume": "38", "page": "265 - 283", "language": "en"}', 'M. Kamal 1938b', 'Kamal M. 1938b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780632">Kamal, M. 1938. “The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (recto).” <i>Annales du Service des antiquités de l’Égypte</i> 38: 265–83.</div>\n</div>', '<div class="csl-entry" id="16780632">———. 1938b. “The Stela of [sḥtp-ı͗b-Ra] in the Egyptian Museum (recto).” <i>Annales du Service des antiquités de l’Égypte</i> 38: 265–83.</div>', '0', NULL),
	(16780649, '2021-08-14', '2021-08-14', '{"id": "16780649", "title": "Abydos. Description des fouilles executées sur l\'emplacement de cette ville", "type": "book", "author": [{"family": "Mariette", "given": "A."}],"volume": "2", "issued": {"date-parts": [["1880"]]},"publisher-place": "Paris", "publisher": "Franck", "language": "fr"}', 'Mariette 1880a', 'Mariette 1880a', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16780649">Mariette, A. 1880. <i>Abydos. Description des fouilles executées sur l’emplacement de cette ville</i>. Vol. 2. Paris: Franck.</div>\n</div>', '<div class="csl-entry" id="16780649">———. 1880a. <i>Abydos. Description des fouilles executées sur l’emplacement de cette ville</i>. Vol. 2. Paris: Franck.</div>', '0', NULL),
	(16781937, '2021-08-14', '2021-08-14', '{"id": "16781937", "title": "Wer wurde eingeweiht in die \'Geheimnisse des Heiligen Platzes\'?", "type": "article-journal", "author": [{"family": "Kubisch", "given": "S."}],"container-title": "Mitteilungen des Deutschen Archäologischen Instituts, Abteilung Kairo", "issued": {"date-parts": [["2003"]]},"volume": "59", "page": "269 - 282", "language": "fr"}', 'Kubisch 2003', 'Kubisch 2003', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16781937">Kubisch, S. 2003. “Wer wurde eingeweiht in die ‘Geheimnisse des Heiligen Platzes’?” <i>Mitteilungen des Deutschen Archäologischen Instituts, Abteilung Kairo</i> 59: 269–82.</div>\n</div>', '<div class="csl-entry" id="16781937">———. 2003. “Wer wurde eingeweiht in die ‘Geheimnisse des Heiligen Platzes’?” <i>Mitteilungen des Deutschen Archäologischen Instituts, Abteilung Kairo</i> 59: 269–82.</div>', '0', NULL),
	(16781939, '2021-08-14', '2024-08-16', '{"id": "16781939", "title": "Ägyptische Hymnen und Gebete", "type": "chapter", "author": [{"family": "Assmann", "given": "J."}],"container-title": "Lieder und Gebete", "issued": {"date-parts": [["1991"]]},"volume": "2", "volume-title": "Religiöse Texte", "page": "827 - 928", "publisher-place": "Gütersloh", "collection-title": "Texte aus der Umwelt des Alten Testaments, 2","collection-number": "6","editor": [{"family": "Kaiser", "given": "O."}],"language": "de"}', 'Assmann 1991', 'Assmann 1991', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16781939">Assmann, J. 1991. “Ägyptische Hymnen und Gebete.” In <i>Lieder und Gebete</i>, edited by O. Kaiser, 2:827–928. Texte aus der Umwelt des Alten Testaments, 2 6. Gütersloh.</div>\n</div>', '<div class="csl-entry" id="16781939">———. 1991. “Ägyptische Hymnen und Gebete.” In <i>Lieder und Gebete</i>, edited by O. Kaiser, 2:827–928. Texte aus der Umwelt des Alten Testaments, 2 6. Gütersloh.</div>', '0', NULL),
	(16782207, '2018-09-14', '2021-08-14', '{"id": "16782207", "title": "Ägyptische Lesestücke zum Gebrauch im akademischen Unterricht. Texte des Mittleren Reiches", "type": "book", "edition": "2", "author": [{"family": "Sethe", "given": "K."}],"issued": {"date-parts": [["1928"]]},"publisher-place": "Leipzig", "publisher": "Hinrichs", "language": "de"}', 'Sethe 1928', 'Sethe 1928', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16782207">Sethe, K. 1928. <i>Ägyptische Lesestücke zum Gebrauch im akademischen Unterricht. Texte des Mittleren Reiches</i>. 2nd ed. Leipzig: Hinrichs.</div>\n</div>', '<div class="csl-entry" id="16782207">———. 1928. <i>Ägyptische Lesestücke zum Gebrauch im akademischen Unterricht. Texte des Mittleren Reiches</i>. 2nd ed. Leipzig: Hinrichs.</div>', '0', NULL),
	(16782335, '2021-08-14', '2022-01-12', '{"id": "16782335", "title": "The Nature and Chronology of the Senwosret III — Amenemhat III Regnal Succession: Some Considerations Based on New Evidence from the Mortuary Temple of Senwosret III at Abydos", "type": "article-journal", "author": [{"family": "Wegner", "given": "J."}],"container-title": "Journal of Near Eastern Studies", "issued": {"date-parts": [["1996"]]},"volume": "55", "number": "4", "page": "249 - 279", "language": "en"}', 'J. Wegner 1996b', 'Wegner J. 1996b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16782335">Wegner, J. 1996. “The Nature and Chronology of the Senwosret III — Amenemhat III Regnal Succession: Some Considerations Based on New Evidence from the Mortuary Temple of Senwosret III at Abydos.” <i>Journal of Near Eastern Studies</i> 55: 249–79.</div>\n</div>', '<div class="csl-entry" id="16782335">———. 1996b. “The Nature and Chronology of the Senwosret III — Amenemhat III Regnal Succession: Some Considerations Based on New Evidence from the Mortuary Temple of Senwosret III at Abydos.” <i>Journal of Near Eastern Studies</i> 55: 249–79.</div>', '0', NULL),
	(16782339, '2021-08-14', '2021-08-14', '{"id": "16782339", "title": "Von der \\"Lehre des Sehetep-jb-Re\\" zur \\"Loyalistischen Lehre\\"", "type": "article-journal", "author": [{"family": "Schipper", "given": "B. U."}],"container-title": "Zeitschrift für ägyptische Sprache und Altertumskunde", "issued": {"date-parts": [["1998"]]},"volume": "125", "number": "2", "page": "161 - 179", "language": "de"}', 'Schipper 1998', 'Schipper 1998', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16782339">Schipper, B. U. 1998. “Von der ‘Lehre des Sehetep-jb-Re’ zur ‘Loyalistischen Lehre.’” <i>Zeitschrift für ägyptische Sprache und Altertumskunde</i> 125: 161–79.</div>\n</div>', '<div class="csl-entry" id="16782339">Schipper, B. U. 1998. “Von der ‘Lehre des Sehetep-jb-Re’ zur ‘Loyalistischen Lehre.’” <i>Zeitschrift für ägyptische Sprache und Altertumskunde</i> 125: 161–79.</div>', '0', NULL),
	(16782596, '2018-09-14', '2024-08-16', '{"id": "16782596", "title": "Rapport sur les fouilles de Tell Edfou (1933)", "type": "book", "author": [{"family": "Alliot", "given": "M."}],"issued": {"date-parts": [["1935"]]},"publisher-place": "Cairo", "publisher": "Institut français d\'archéologie orientale", "collection-title": "Fouilles de l\'Institut français d\'archéologie orientale du Caire","collection-number": "10 (2)","language": "fr"}', 'Alliot 1935a', 'Alliot 1935a', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16782596">Alliot, M. 1935. <i>Rapport sur les fouilles de Tell Edfou (1933)</i>. Fouilles de l’Institut français d’archéologie orientale du Caire, 10 (2). Cairo: Institut français d’archéologie orientale.</div>\n</div>', '<div class="csl-entry" id="16782596">———. 1935a. <i>Rapport sur les fouilles de Tell Edfou (1933)</i>. Fouilles de l’Institut français d’archéologie orientale du Caire, 10 (2). Cairo: Institut français d’archéologie orientale.</div>', '0', NULL),
	(16783383, '2021-08-14', '2021-08-14', '{"id": "16783383", "title": "Recherches sur la classe moyenne au Moyen Empire", "type": "chapter", "author": [{"family": "Andreu", "given": "G."}],"container-title": "Geschichte, Verwaltungs- und Wirtschaftsgeschichte, Rechtsgeschichte, Nachbarkulturen. Akten des vierten Internationalen Ägyptologen-Kongresses, München 1985", "issued": {"date-parts": [["1991"]]},"page": "15 - 26", "publisher-place": "Hamburg", "collection-title": "Studien zur altägyptischen Kultur. Beihefte","collection-number": "4","editor": [{"family": "Schoske", "given": "S."}],"language": "fr"}', 'Andreu 1991b', 'Andreu 1991b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16783383">Andreu, G. 1991. “Recherches sur la classe moyenne au Moyen Empire.” In <i>Geschichte, Verwaltungs- und Wirtschaftsgeschichte, Rechtsgeschichte, Nachbarkulturen. Akten des vierten Internationalen Ägyptologen-Kongresses, München 1985</i>, edited by S. Schoske, 15–26. Studien zur altägyptischen Kultur. Beihefte 4. Hamburg.</div>\n</div>', '<div class="csl-entry" id="16783383">———. 1991b. “Recherches sur la classe moyenne au Moyen Empire.” In <i>Geschichte, Verwaltungs- und Wirtschaftsgeschichte, Rechtsgeschichte, Nachbarkulturen. Akten des vierten Internationalen Ägyptologen-Kongresses, München 1985</i>, edited by S. Schoske, 15–26. Studien zur altägyptischen Kultur. Beihefte 4. Hamburg.</div>', '0', NULL),
	(16784382, '2018-09-14', '2024-08-16', '{"id": "16784382", "title": "Petits monuments et petits textes recueillis en Égypte", "type": "article-journal", "author": [{"family": "Bouriant", "given": "U."}],"container-title": "Recueil de travaux rélatifs à la philologie et à l\'archéologie égyptiennes et assyriennes", "issued": {"date-parts": [["1890"]]},"volume": "13", "page": "48 - 52", "language": "fr"}', 'Bouriant 1890b', 'Bouriant 1890b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16784382">Bouriant, U. 1890. “Petits monuments et petits textes recueillis en Égypte.” <i>Recueil de travaux rélatifs à la philologie et à l’archéologie égyptiennes et assyriennes</i> 13: 48–52.</div>\n</div>', '<div class="csl-entry" id="16784382">———. 1890b. “Petits monuments et petits textes recueillis en Égypte.” <i>Recueil de travaux rélatifs à la philologie et à l’archéologie égyptiennes et assyriennes</i> 13: 48–52.</div>', '0', NULL),
	(16784725, '2021-08-14', '2021-08-14', '{"id": "16784725", "title": "Un nouvel Exemple de Vizir divinisé dans l\'Égypte ancienne", "type": "article-journal", "author": [{"family": "Alliot", "given": "M."}],"container-title": "Bulletin de l\'Institut Français d\'Archéologie Orientale", "issued": {"date-parts": [["1935"]]},"volume": "37", "page": "93 - 160", "language": "fr"}', 'Alliot 1935b', 'Alliot 1935b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16784725">Alliot, M. 1935. “Un nouvel Exemple de Vizir divinisé dans l’Égypte ancienne.” <i>Bulletin de l’Institut Français d’Archéologie Orientale</i> 37: 93–160.</div>\n</div>', '<div class="csl-entry" id="16784725">———. 1935b. “Un nouvel Exemple de Vizir divinisé dans l’Égypte ancienne.” <i>Bulletin de l’Institut Français d’Archéologie Orientale</i> 37: 93–160.</div>', '0', NULL);
INSERT INTO `publications` (`publications_id`, `date_created`, `date_changed`, `csl_json`, `author_year`, `author_year_sort`, `year`, `html_entry`, `html_entry_truncated`, `oeb_id`, `digital_identifier`) VALUES
	(16789095, '2018-09-14', '2018-09-14', '{"id": "16789095", "title": "Les inscriptions d\'Edfou, du début de la XII dynastie au début de la XVIII dynastie", "type": "article-journal", "author": [{"family": "Vernus", "given": "P."}],"container-title": "L\'Information historique", "issued": {"date-parts": [["1988"]]},"volume": "50", "number": "1", "page": "14 - 19", "language": "fr"}', 'Vernus 1988', 'Vernus 1988', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16789095">Vernus, P. 1988. “Les inscriptions d’Edfou, du début de la XII dynastie au début de la XVIII dynastie.” <i>L’Information historique</i> 50: 14–19.</div>\n</div>', '<div class="csl-entry" id="16789095">———. 1988. “Les inscriptions d’Edfou, du début de la XII dynastie au début de la XVIII dynastie.” <i>L’Information historique</i> 50: 14–19.</div>', '0', NULL),
	(16789904, '2018-09-14', '2021-08-14', '{"id": "16789904", "title": "Court Officials of the Egyptian Middle Kingdom", "type": "book", "author": [{"family": "Grajetzki", "given": "W."}],"issued": {"date-parts": [["2009"]]},"publisher-place": "London", "publisher": "Duckworth Egyptology", "language": "en"}', 'Grajetzki 2009a', 'Grajetzki 2009a', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16789904">Grajetzki, W. 2009. <i>Court Officials of the Egyptian Middle Kingdom</i>. London: Duckworth Egyptology.</div>\n</div>', '<div class="csl-entry" id="16789904">———. 2009a. <i>Court Officials of the Egyptian Middle Kingdom</i>. London: Duckworth Egyptology.</div>', '0', NULL),
	(16790475, '2021-08-14', '2022-01-12', '{"id": "16790475", "title": "Die Thebanische Nekropole: Zum Wandel des Grabgedankens von der XVIII. bis zur XX. Dynastie", "type": "book", "author": [{"family": "Kampp", "given": "F."}],"issued": {"date-parts": [["1996"]]},"publisher-place": "Mainz", "publisher": "von Zabern", "collection-title": "Theben","collection-number": "13","language": "de"}', 'Kampp 1996', 'Kampp 1996', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16790475">Kampp, F. 1996. <i>Die Thebanische Nekropole: Zum Wandel des Grabgedankens von der XVIII. bis zur XX. Dynastie</i>. Theben 13. Mainz: von Zabern.</div>\n</div>', '<div class="csl-entry" id="16790475">Kampp, F. 1996. <i>Die Thebanische Nekropole: Zum Wandel des Grabgedankens von der XVIII. bis zur XX. Dynastie</i>. Theben 13. Mainz: von Zabern.</div>', '0', NULL),
	(16790515, '2018-09-14', '2021-08-14', '{"id": "16790515", "title": "Edfou du début de la XIIe Dynastie au début de la XVIIIe Dynastie: Études philologiques, sociologiques et historiques d\'un corpus documentaire de l\'Égypte pharaonique. Thèse de doctorat d\'État", "type": "thesis", "author": [{"family": "Vernus", "given": "P."}],"issued": {"date-parts": [["1987"]]},"publisher-place": "Paris", "publisher": "Université Paris-Sorbonne", "language": "fr"}', 'Vernus 1987b', 'Vernus 1987b', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16790515">Vernus, P. 1987. “Edfou du début de la XIIe Dynastie au début de la XVIIIe Dynastie: Études philologiques, sociologiques et historiques d’un corpus documentaire de l’Égypte pharaonique. Thèse de doctorat d’État.” Paris: Université Paris-Sorbonne.</div>\n</div>', '<div class="csl-entry" id="16790515">———. 1987b. “Edfou du début de la XIIe Dynastie au début de la XVIIIe Dynastie: Études philologiques, sociologiques et historiques d’un corpus documentaire de l’Égypte pharaonique. Thèse de doctorat d’État.” Paris: Université Paris-Sorbonne.</div>', '0', NULL),
	(16790807, '2021-08-14', '2021-08-14', '{"id": "16790807", "title": "The Cairo stela of Sehetepibre (CG 20538): borrowings and innovation", "type": "chapter", "author": [{"family": "Leprohon", "given": "R. J."}],"container-title": "Archaism and Innovation: Studies in the Culture of Middle Kingdom Egypt", "issued": {"date-parts": [["2009"]]},"page": "277 - 294", "publisher-place": "New Haven", "editor": [{"family": "Silverman", "given": "D. P."},{"family": "Simpson", "given": "W. K."},{"family": "Wegner", "given": "J."}],"language": "en"}', 'Leprohon 2009', 'Leprohon 2009', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16790807">Leprohon, R. J. 2009. “The Cairo stela of Sehetepibre (CG 20538): borrowings and innovation.” In <i>Archaism and Innovation: Studies in the Culture of Middle Kingdom Egypt</i>, edited by D. P. Silverman, W. K. Simpson, and J. Wegner, 277–94. New Haven.</div>\n</div>', '<div class="csl-entry" id="16790807">———. 2009. “The Cairo stela of Sehetepibre (CG 20538): borrowings and innovation.” In <i>Archaism and Innovation: Studies in the Culture of Middle Kingdom Egypt</i>, edited by D. P. Silverman, W. K. Simpson, and J. Wegner, 277–94. New Haven.</div>', '0', NULL),
	(16790850, '2021-08-14', '2021-08-14', '{"id": "16790850", "title": "Old and Middle Kingdom Theban Tombs", "type": "book", "author": [{"family": "Soliman", "given": "R."}],"issued": {"date-parts": [["2009"]]},"publisher-place": "London", "language": "en"}', 'Soliman 2009', 'Soliman 2009', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16790850">Soliman, R. 2009. <i>Old and Middle Kingdom Theban Tombs</i>. London.</div>\n</div>', '<div class="csl-entry" id="16790850">Soliman, R. 2009. <i>Old and Middle Kingdom Theban Tombs</i>. London.</div>', '0', NULL),
	(16791032, '2018-09-14', '2021-08-14', '{"id": "16791032", "title": "The Museum\'s Excavations at Thebes", "type": "article-journal", "author": [{"family": "Winlock", "given": "H. E."}],"container-title": "Bulletin of the Metropolitan Museum of Art", "issued": {"date-parts": [["1923"]]},"volume": "18", "number": "12", "page": "11 - 39", "language": "en"}', 'Winlock 1923', 'Winlock 1923', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16791032">Winlock, H. E. 1923. “The Museum’s Excavations at Thebes.” <i>Bulletin of the Metropolitan Museum of Art</i> 18: 11–39.</div>\n</div>', '<div class="csl-entry" id="16791032">———. 1923. “The Museum’s Excavations at Thebes.” <i>Bulletin of the Metropolitan Museum of Art</i> 18: 11–39.</div>', '0', NULL);
INSERT INTO `publications` (`publications_id`, `date_created`, `date_changed`, `csl_json`, `author_year`, `author_year_sort`, `year`, `html_entry`, `html_entry_truncated`, `oeb_id`, `digital_identifier`) VALUES
	(16792678, '2018-09-14', '2018-09-14', '{"id": "16792678", "title": "Those Who (Still) Live on Earth: A Study of the Ancient Egyptian Appeal to the Living Texts", "type": "thesis", "author": [{"family": "Shubert", "given": "S. B."}],"issued": {"date-parts": [["2007"]]},"publisher-place": "Toronto", "publisher": "University of Toronto", "language": "en"}', 'Shubert 2007', 'Shubert 2007', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16792678">Shubert, S. B. 2007. “Those Who (Still) Live on Earth: A Study of the Ancient Egyptian Appeal to the Living Texts.” Toronto: University of Toronto.</div>\n</div>', '<div class="csl-entry" id="16792678">Shubert, S. B. 2007. “Those Who (Still) Live on Earth: A Study of the Ancient Egyptian Appeal to the Living Texts.” Toronto: University of Toronto.</div>', '0', NULL),
	(16792883, '2021-08-14', '2021-08-14', '{"id": "16792883", "title": "It is my good name that you should remember: Egyptian biographical texts on Middle Kingdom stelae", "type": "book", "author": [{"family": "Landgráfová", "given": "R."}],"issued": {"date-parts": [["2011"]]},"publisher-place": "Prague", "publisher": "Faculty of Arts, Charles University in Prague, Czech Institute of Egyptology", "language": "es"}', 'Landgráfová 2011', 'Landgráfová 2011', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16792883">Landgráfová, R. 2011. <i>It is my good name that you should remember: Egyptian biographical texts on Middle Kingdom stelae</i>. Prague: Faculty of Arts, Charles University in Prague, Czech Institute of Egyptology.</div>\n</div>', '<div class="csl-entry" id="16792883">Landgráfová, R. 2011. <i>It is my good name that you should remember: Egyptian biographical texts on Middle Kingdom stelae</i>. Prague: Faculty of Arts, Charles University in Prague, Czech Institute of Egyptology.</div>', '0', NULL),
	(16793969, '2018-09-14', '2018-09-14', '{"id": "16793969", "title": "Un corps de police de l\'Égypte pharaonique", "type": "article-journal", "author": [{"family": "Yoyotte", "given": "J."}],"container-title": "Revue d\'égyptologie", "issued": {"date-parts": [["1952"]]},"volume": "9", "page": "139-151", "language": "fr"}', 'Yoyotte 1952', 'Yoyotte 1952', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16793969">Yoyotte, J. 1952. “Un corps de police de l’Égypte pharaonique.” <i>Revue d’égyptologie</i> 9: 139–51.</div>\n</div>', '<div class="csl-entry" id="16793969">Yoyotte, J. 1952. “Un corps de police de l’Égypte pharaonique.” <i>Revue d’égyptologie</i> 9: 139–51.</div>', '0', NULL);
INSERT INTO `publications` (`publications_id`, `date_created`, `date_changed`, `csl_json`, `author_year`, `author_year_sort`, `year`, `html_entry`, `html_entry_truncated`, `oeb_id`, `digital_identifier`) VALUES
	(16809058, '2024-08-16', '2024-08-16', '{"id": "16809058", "title": "L\'Égypte, parfums d\'histoire", "type": "book", "editor": [{"family": "Grasse", "given": "M.-C."}],"issued": {"date-parts": [["2003"]]},"publisher-place": "Paris", "publisher": "Somogy", "language": "fr"}', 'Grasse 2003', 'Grasse 2003', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16809058">Grasse, M.-C., ed. 2003. <i>L’Égypte, parfums d’histoire</i>. Paris: Somogy.</div>\n</div>', '<div class="csl-entry" id="16809058">Grasse, M.-C., ed. 2003. <i>L’Égypte, parfums d’histoire</i>. Paris: Somogy.</div>', '0', NULL);
INSERT INTO `publications` (`publications_id`, `date_created`, `date_changed`, `csl_json`, `author_year`, `author_year_sort`, `year`, `html_entry`, `html_entry_truncated`, `oeb_id`, `digital_identifier`) VALUES
	(16812265, '2025-07-04', '2025-07-04', '{"id": "16812265", "title": "Min, l\'Horus victorieux: le dieu Min au Moyen Empire", "type": "book", "author": [{"family": "Olette-Pelletier", "given": "J.-G."}],"issued": {"date-parts": [["2023"]]},"publisher-place": "Montpellier", "publisher": "Université Paul Valéry", "collection-title": "CENiM","collection-number": "33","language": "fr"}', 'Olette-Pelletier 2023', 'Olette-Pelletier 2023', 0, '<div class="csl-bib-body">\n  <div class="csl-entry" id="16812265">Olette-Pelletier, J.-G. 2023. <i>Min, l’Horus victorieux: le dieu Min au Moyen Empire</i>. CENiM 33. Montpellier: Université Paul Valéry.</div>\n</div>', '<div class="csl-entry" id="16812265">———. 2023. <i>Min, l’Horus victorieux: le dieu Min au Moyen Empire</i>. CENiM 33. Montpellier: Université Paul Valéry.</div>', '0', NULL);

-- Dumping structure for function www10000ver6.record_id_from_id
DELIMITER //
CREATE FUNCTION `record_id_from_id`(`id` INT
) RETURNS int(11)
    DETERMINISTIC
    COMMENT 'returns the record_id based on id'
BEGIN

RETURN CAST((id & 0x7FFFFF) AS SIGNED);

END//
DELIMITER ;

-- Dumping structure for function www10000ver6.search_transl
DELIMITER //
CREATE FUNCTION `search_transl`(`transl` VARCHAR(4000) CHARSET utf8mb4






) RETURNS varchar(4000) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    DETERMINISTIC
    COMMENT 'Forms a pseudo-Latin value used for searching Egyptian transliteration passages. This is required because MySQL does not search for Unicode transliteration values correctly without a custom user-defined UCA collation. And creating a user-defined UCA collation requires root rights'
BEGIN
DECLARE pos, endPos INT;
DECLARE curChar CHAR(1);
DECLARE result VARCHAR(4000);
IF (ISNULL(transl)) THEN
RETURN NULL;
END IF;
SET endPos = CHAR_LENGTH(transl);
SET pos = 1;
SET result = "";

WHILE pos <= endPos DO
SET curChar = SUBSTRING(transl, pos, 1);
CASE
WHEN  curChar = "Ꜣ" COLLATE utf8mb4_bin OR curChar = "ꜣ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"a");
WHEN  curChar = "j" or curChar = "ı" or curChar = "i" or curChar = "y" THEN SET result = CONCAT(result,"b");
WHEN  curChar = "͗" COLLATE utf8mb4_bin OR curChar = "҆" COLLATE utf8mb4_bin OR curChar =  "̱"  COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"");
WHEN  curChar = "Ꜥ" COLLATE utf8mb4_bin OR curChar = "ꜥ"  COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"c");
WHEN  curChar = "w" THEN SET result = CONCAT(result,"d");
WHEN  curChar = "b" THEN SET result = CONCAT(result,"e");
WHEN  curChar = "p" THEN SET result = CONCAT(result,"f");
WHEN  curChar = "f" THEN SET result = CONCAT(result,"g");
WHEN  curChar = "m" THEN SET result = CONCAT(result,"h");
WHEN  curChar = "n" THEN SET result = CONCAT(result,"i");
WHEN  curChar = "r" THEN SET result = CONCAT(result,"j");
WHEN  curChar = "h" COLLATE utf8mb4_bin or curChar = "H" COLLATE utf8mb4_bin  THEN 
	IF  pos+1 <= endPos THEN  
		IF  SUBSTRING(transl, pos+1, 1) = "̱" COLLATE utf8mb4_bin THEN 
			SET result = CONCAT(result, "n");
		ELSE 
			SET result = CONCAT(result, "k");
		END IF;
	ELSE 
		SET result = CONCAT(result, "k");
	END IF;
WHEN  curChar = "ḥ" COLLATE utf8mb4_bin or curChar = "Ḥ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"l");
WHEN  curChar = "ḫ" COLLATE utf8mb4_bin or curChar = "Ḫ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"m");
WHEN  curChar = "ẖ" COLLATE utf8mb4_bin  THEN SET result = CONCAT(result,"n");
WHEN  curChar = "z"  THEN SET result = CONCAT(result,"o");
WHEN  curChar = "s" COLLATE utf8mb4_bin or curChar = "S" COLLATE utf8mb4_bin or curChar = "ś" COLLATE utf8mb4_bin or curChar = "Ś" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"p");
WHEN  curChar = "š" COLLATE utf8mb4_bin or curChar = "Š" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"q");
WHEN  curChar = "q" or curChar = "ḳ" COLLATE utf8mb4_bin or curChar = "Ḳ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"r");
WHEN  curChar = "k" COLLATE utf8mb4_bin or curChar = "k" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"s");
WHEN  curChar = "g" THEN SET result = CONCAT(result,"t");
WHEN  curChar = "t" COLLATE utf8mb4_bin or curChar = "T" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"u");
WHEN  curChar = "ṯ" COLLATE utf8mb4_bin or curChar = "Ṯ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"v");
WHEN  curChar = "d" COLLATE utf8mb4_bin or curChar = "D" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"w");
WHEN  curChar = "ḏ" COLLATE utf8mb4_bin or curChar = "Ḏ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"x");
WHEN  curChar = "?" or curChar = "(" or curChar = ")" or curChar = "[" or curChar = "]" or curChar = "."  or curChar = "⸗" THEN SET result = result;
WHEN  curChar = " " or curChar = "/"  or curChar = "-"  THEN SET result = CONCAT(result," ");
ELSE SET result = CONCAT(result,curChar);
END CASE;
SET pos = pos +1 ;
END WHILE;
IF (result = '') THEN
RETURN NULL;
END IF;
RETURN result;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.siblings_temp
CREATE TABLE IF NOT EXISTS `siblings_temp` (
  `first_id` int(11) NOT NULL,
  `second_id` int(11) NOT NULL,
  PRIMARY KEY (`first_id`,`second_id`),
  KEY `first_id` (`first_id`),
  KEY `second_id` (`second_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='A table generated by the siblings_temp_calc procedure that contains Child-Parent pairs from `attestations` and `persons`. ';

-- Dumping data for table www10000ver6.siblings_temp: ~26.469 rows (approximately)

-- Dumping structure for procedure www10000ver6.siblings_temp_calc
DELIMITER //
CREATE PROCEDURE `siblings_temp_calc`()
BEGIN

DELETE from siblings_temp;

INSERT INTO siblings_temp ( first_id, second_id )
SELECT DISTINCT bonds.subject_id, bonds.object_id
FROM bonds
WHERE bonds.predicate="SiblingOf" AND EXISTS(SELECT * FROM siblings_temp WHERE first_id=subject_id AND second_id=object_id  ) = 0;

INSERT INTO siblings_temp ( second_id, first_id )
SELECT DISTINCT bonds.subject_id, bonds.object_id
FROM bonds
WHERE bonds.predicate="SiblingOf" AND EXISTS(SELECT * FROM siblings_temp WHERE second_id=subject_id AND first_id=object_id  ) = 0;

INSERT INTO siblings_temp ( first_id, second_id )
SELECT DISTINCT persons_bonds.subject_id, persons_bonds.object_id
FROM persons_bonds
WHERE persons_bonds.predicate="SiblingOf" AND EXISTS(SELECT * FROM siblings_temp WHERE first_id=subject_id AND second_id=object_id  ) = 0;

INSERT INTO siblings_temp ( second_id, first_id )
SELECT DISTINCT persons_bonds.subject_id, persons_bonds.object_id
FROM persons_bonds
WHERE persons_bonds.predicate="SiblingOf" AND EXISTS(SELECT * FROM siblings_temp WHERE second_id=subject_id AND first_id=object_id  ) = 0;

INSERT INTO siblings_temp ( first_id, second_id )
SELECT DISTINCT children_temp.child_id, children_temp_1.child_id
FROM children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.parent_id = children_temp_1.parent_id AND  children_temp.child_id <> children_temp_1.child_id  
WHERE EXISTS(SELECT * FROM siblings_temp WHERE siblings_temp.first_id=children_temp.child_id AND siblings_temp.second_id=children_temp_1.child_id  ) = 0;

INSERT INTO siblings_temp ( second_id, first_id )
SELECT DISTINCT children_temp.child_id, children_temp_1.child_id
FROM children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.parent_id = children_temp_1.parent_id AND  children_temp.child_id <> children_temp_1.child_id  
WHERE EXISTS(SELECT * FROM siblings_temp WHERE siblings_temp.second_id=children_temp.child_id AND siblings_temp.first_id=children_temp_1.child_id  ) = 0;

INSERT INTO siblings_temp ( first_id, second_id )
SELECT DISTINCT bonds.subject_id, children_temp.parent_id
FROM (((bond_wordings INNER JOIN bonds ON bond_wordings.wording = bonds.wording) INNER JOIN attestations ON bonds.object_id = attestations.attestations_id) INNER JOIN children_temp ON attestations.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id
WHERE bond_wordings.subject_is_sibling_of_objects_father<>0 AND attestations_2.gender="m" AND EXISTS(SELECT * FROM siblings_temp WHERE second_id=children_temp.parent_id AND first_id=bonds.subject_id  ) = 0;

INSERT INTO siblings_temp ( second_id, first_id)
SELECT DISTINCT bonds.subject_id, children_temp.parent_id
FROM (((bond_wordings INNER JOIN bonds ON bond_wordings.wording = bonds.wording) INNER JOIN attestations ON bonds.object_id = attestations.attestations_id) INNER JOIN children_temp ON attestations.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id
WHERE bond_wordings.subject_is_sibling_of_objects_father<>0 AND attestations_2.gender="m" AND EXISTS(SELECT * FROM siblings_temp WHERE first_id=children_temp.parent_id AND second_id=bonds.subject_id  ) = 0;


INSERT INTO siblings_temp ( first_id, second_id )
SELECT DISTINCT bonds.subject_id, children_temp.parent_id
FROM (((bond_wordings INNER JOIN bonds ON bond_wordings.wording = bonds.wording) INNER JOIN attestations ON bonds.object_id = attestations.attestations_id) INNER JOIN children_temp ON attestations.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id
WHERE bond_wordings.subject_is_sibling_of_objects_mother<>0 AND attestations_2.gender="f" AND EXISTS(SELECT * FROM siblings_temp WHERE second_id=children_temp.parent_id AND first_id=bonds.subject_id  ) = 0;

INSERT INTO siblings_temp ( second_id, first_id)
SELECT bonds.subject_id, children_temp.parent_id
FROM (((bond_wordings INNER JOIN bonds ON bond_wordings.wording = bonds.wording) INNER JOIN attestations ON bonds.object_id = attestations.attestations_id) INNER JOIN children_temp ON attestations.attestations_id = children_temp.child_id) INNER JOIN attestations AS attestations_2 ON children_temp.parent_id = attestations_2.attestations_id
WHERE bond_wordings.subject_is_sibling_of_objects_mother<>0 AND attestations_2.gender="f" AND EXISTS(SELECT * FROM siblings_temp WHERE first_id=children_temp.parent_id AND second_id=bonds.subject_id  ) = 0;



END//
DELIMITER ;

-- Dumping structure for function www10000ver6.sort_mixed
DELIMITER //
CREATE FUNCTION `sort_mixed`(`input` VARCHAR(255)



) RETURNS varchar(255) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    NO SQL
    DETERMINISTIC
    COMMENT 'Generates sort values for fields mixing Egyptian transliteration with normal text, where # triggers a change from normal text (default) to unicode transliteration and back'
BEGIN
DECLARE pos, oldpos INT;
DECLARE is_translit BOOLEAN;
DECLARE result VARCHAR(255);
SET is_translit = FALSE;
SET pos = LOCATE("#", input);
SET oldpos = 0;
SET result = "";
WHILE pos > 0 DO

IF is_translit THEN SET result = CONCAT(result, "zz", sort_transl(SUBSTRING(input, oldpos+1, pos-1-oldpos)));
ELSE SET  result = CONCAT(result, SUBSTRING(input, oldpos+1, pos-1-oldpos));
END IF;

SET  oldpos = pos;
SET is_translit = NOT  is_translit;
SET pos = LOCATE("#", input, oldpos+1);
END WHILE;
IF is_translit THEN SET result = CONCAT(result, "zz", sort_transl(SUBSTRING(input, oldpos+1)));
ELSE SET  result = CONCAT(result, SUBSTRING(input, oldpos+1));
END IF;

RETURN result;
END//
DELIMITER ;

-- Dumping structure for function www10000ver6.sort_transl
DELIMITER //
CREATE FUNCTION `sort_transl`(`transl` VARCHAR(4000) CHARSET utf8mb4






) RETURNS varchar(4000) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    DETERMINISTIC
    COMMENT 'Forms a pseudo-Latin value used for sorting Egyptian transliteration passages. This is required because MySQL does not sort Unicode transliteration values correctly without a custom user-defined UCA collation. And creating a user-defined UCA collation requires root rights'
BEGIN
DECLARE pos, endPos INT;
DECLARE curChar CHAR(1);
DECLARE result VARCHAR(4000);
IF (ISNULL(transl)) THEN
RETURN NULL;
END IF;
SET endPos = CHAR_LENGTH(transl);
SET pos = 1;
SET result = "";

WHILE pos <= endPos DO
SET curChar = SUBSTRING(transl, pos, 1);
CASE
WHEN  curChar = "Ꜣ" COLLATE utf8mb4_bin OR curChar = "ꜣ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"a");
WHEN  curChar = "j" or curChar = "ı" or curChar = "i" or curChar = "y" THEN SET result = CONCAT(result,"b");
WHEN  curChar = "͗" COLLATE utf8mb4_bin OR curChar = "҆" COLLATE utf8mb4_bin OR curChar =  "̱"  COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"");
WHEN  curChar = "Ꜥ" COLLATE utf8mb4_bin OR curChar = "ꜥ"  COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"c");
WHEN  curChar = "w" THEN SET result = CONCAT(result,"d");
WHEN  curChar = "b" THEN SET result = CONCAT(result,"e");
WHEN  curChar = "p" THEN SET result = CONCAT(result,"f");
WHEN  curChar = "f" THEN SET result = CONCAT(result,"g");
WHEN  curChar = "m" THEN SET result = CONCAT(result,"h");
WHEN  curChar = "n" THEN SET result = CONCAT(result,"i");
WHEN  curChar = "r" THEN SET result = CONCAT(result,"j");
WHEN  curChar = "h" COLLATE utf8mb4_bin or curChar = "H" COLLATE utf8mb4_bin  THEN 
	IF  pos+1 <= endPos THEN  
		IF  SUBSTRING(transl, pos+1, 1) = "̱" COLLATE utf8mb4_bin THEN 
			SET result = CONCAT(result, "n");
		ELSE 
			SET result = CONCAT(result, "k");
		END IF;
	ELSE 
		SET result = CONCAT(result, "k");
	END IF;
WHEN  curChar = "ḥ" COLLATE utf8mb4_bin or curChar = "Ḥ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"l");
WHEN  curChar = "ḫ" COLLATE utf8mb4_bin or curChar = "Ḫ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"m");
WHEN  curChar = "ẖ" COLLATE utf8mb4_bin  THEN SET result = CONCAT(result,"n");
WHEN  curChar = "z"  THEN SET result = CONCAT(result,"o");
WHEN  curChar = "s" COLLATE utf8mb4_bin or curChar = "S" COLLATE utf8mb4_bin or curChar = "ś" COLLATE utf8mb4_bin or curChar = "Ś" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"p");
WHEN  curChar = "š" COLLATE utf8mb4_bin or curChar = "Š" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"q");
WHEN  curChar = "q" or curChar = "ḳ" COLLATE utf8mb4_bin or curChar = "Ḳ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"r");
WHEN  curChar = "k" COLLATE utf8mb4_bin or curChar = "k" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"s");
WHEN  curChar = "g" THEN SET result = CONCAT(result,"t");
WHEN  curChar = "t" COLLATE utf8mb4_bin or curChar = "T" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"u");
WHEN  curChar = "ṯ" COLLATE utf8mb4_bin or curChar = "Ṯ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"v");
WHEN  curChar = "d" COLLATE utf8mb4_bin or curChar = "D" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"w");
WHEN  curChar = "ḏ" COLLATE utf8mb4_bin or curChar = "Ḏ" COLLATE utf8mb4_bin THEN SET result = CONCAT(result,"x");
WHEN  curChar = "?" or curChar = "(" or curChar = ")" or curChar = "[" or curChar = "]" THEN SET result = result;
WHEN  curChar = "⸗" or curChar = "="  THEN SET result = CONCAT(result,"-");
WHEN  curChar = " " or curChar = "/"  or curChar = "-"  THEN SET result = CONCAT(result," ");
ELSE SET result = CONCAT(result,curChar);
END CASE;
SET pos = pos +1 ;
END WHILE;
IF (result = '') THEN
RETURN NULL;
END IF;
RETURN result;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.spellings
CREATE TABLE IF NOT EXISTS `spellings` (
  `spellings_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `personal_names_id` int(11) DEFAULT NULL COMMENT 'ID of the personal name corresponding to the preferred reading of the spelling',
  `spelling` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'The spelling of the name in in JSesh-compatible MdC codes',
  `spelling_norm` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Normalized spelling',
  `ranke` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The corresponding entry in Ranke, *Personennamen*',
  `usage_area` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the region where the spelling was predominantly used',
  `usage_area_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_area`',
  `usage_period` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period when the spelling was predominantly used in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)* ',
  `usage_period_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_period`',
  PRIMARY KEY (`spellings_id`),
  UNIQUE KEY `name_and_spelling` (`personal_names_id`,`spelling`),
  KEY `spelling_norm` (`spelling_norm`),
  KEY `personal_names_id_idx` (`personal_names_id`),
  CONSTRAINT `FK_spellings_personal_names` FOREIGN KEY (`personal_names_id`) REFERENCES `personal_names` (`personal_names_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 29__  \nEach record in this table represents a spelling type of a personal name. Generic entries with empty spellings are used for names attested in sources accessible only in transliteration or translation.    \n*Note:* On the back end, a script uses [JSesh](http://jsesh.qenherkhopeshef.org/) to generate PNG graphical files corresponding to MdC codes. These graphical files get names according to `spellings_id` and appear in the online database.   ';

-- Dumping data for table www10000ver6.spellings: ~21.837 rows (approximately)
INSERT INTO `spellings` (`spellings_id`, `date_created`, `date_changed`, `personal_names_id`, `spelling`, `spelling_norm`, `ranke`, `usage_area`, `usage_area_note`, `usage_period`, `usage_period_note`) VALUES
	(243269891, '2021-08-14', '2021-08-14', 142606503, 'HAt:t*Z1-A51-t:Z2', 'F4 X1 Z1 A51 X1 Z2 ', NULL, NULL, NULL, NULL, NULL),
	(243269962, '2018-09-14', '2018-09-14', 142606665, 'nfr-Htp:t*p', 'F35 R4 X1 Q3 ', NULL, NULL, NULL, NULL, NULL),
	(243270127, '2018-09-14', '2018-09-14', 142606781, 'n:n-i', 'N35 N35 M17 ', NULL, NULL, NULL, NULL, NULL),
	(243270479, '2021-08-14', '2021-08-14', 142606810, '<ra-s-Htp:t*p-ib>', 'N5 S29 R4 X1 Q3 F34 ', NULL, NULL, NULL, NULL, NULL),
	(243270912, '2021-08-14', '2021-08-14', 142606810, 'ra-s-Htp:t*p-ib', 'N5 S29 R4 X1 Q3 F34 ', NULL, NULL, NULL, NULL, NULL),
	(243271539, '2018-09-14', '2018-09-14', 142607586, 'ib-Z1-i-a:mw', 'F34 Z1 M17 D36 N35 N35 N35 ', NULL, NULL, NULL, NULL, NULL),
	(243271541, '2021-08-14', '2021-08-14', 142607262, 'D37:D37-t&w', 'D37 D37 X1 G43 ', NULL, NULL, NULL, NULL, NULL),
	(243271544, '2021-08-14', '2021-08-14', 142607588, 'T:n-t*X3:X4:Z2-ib:Z1', 'V13 N35 X1 X3 X4 Z2 F34 Z1 ', NULL, NULL, NULL, NULL, NULL),
	(243271545, '2021-08-14', '2021-08-14', 142607035, 'ii-i-D54-ib*Z1:r-f', 'M18 M17 D54 F34 Z1 D21 I9 ', NULL, NULL, NULL, NULL, NULL),
	(243271687, '2021-08-14', '2021-08-14', 142607655, 'G15-D37:D37:t', 'G15 D37 D37 X1 ', NULL, NULL, NULL, NULL, NULL),
	(243271807, '2021-08-14', '2021-08-14', 142607471, 'HA*anx:f', 'M16 S34 I9 ', NULL, NULL, NULL, NULL, NULL),
	(243271808, '2021-08-14', '2021-08-14', 142607084, 'b-r:Z1-f', 'D58 D21 Z1 I9 ', NULL, NULL, NULL, NULL, NULL),
	(243272603, '2018-09-14', '2018-09-14', 142606781, 'n:n-i-i', 'N35 N35 M17 M17 ', NULL, NULL, NULL, NULL, NULL),
	(243272604, '2018-09-14', '2018-09-14', 142607015, 'x:a-i-i-w', 'Aa1 D36 M17 M17 G43 ', NULL, NULL, NULL, NULL, NULL),
	(243274280, '2021-08-14', '2021-08-14', 142606810, 'ra:Z1-s-Htp:t-p:ib', 'N5 Z1 S29 R4 X1 Q3 F34 ', NULL, NULL, NULL, NULL, NULL),
	(243277338, '2021-08-14', '2021-08-14', 142606810, 'ra Z1 s Htp:t*p ib Z1', 'N5 Z1 S29 R4 X1 Q3 F34 Z1 ', NULL, NULL, NULL, NULL, NULL);
INSERT INTO `spellings` (`spellings_id`, `date_created`, `date_changed`, `personal_names_id`, `spelling`, `spelling_norm`, `ranke`, `usage_area`, `usage_area_note`, `usage_period`, `usage_period_note`) VALUES
	(243279824, '2021-08-14', '2021-08-14', 142606810, 'ra:s Htp:t*p', 'N5 S29 R4 X1 Q3 ', NULL, NULL, NULL, NULL, NULL),
	(243281109, '2021-08-14', '2021-08-14', 142607655, 'G16A di di t', 'G16 X8 X8 X1 ', NULL, NULL, NULL, NULL, NULL),
	(243285146, '2024-08-16', '2024-08-16', 142610432, 'xa:a:Y1', 'N28 D36 Y1 ', NULL, NULL, NULL, NULL, NULL);
INSERT INTO `spellings` (`spellings_id`, `date_created`, `date_changed`, `personal_names_id`, `spelling`, `spelling_norm`, `ranke`, `usage_area`, `usage_area_note`, `usage_period`, `usage_period_note`) VALUES
	(243289983, '2024-08-16', '2024-08-16', 142611495, 'G5 G26', 'G5 G26 ', NULL, NULL, NULL, NULL, NULL);

-- Dumping structure for table www10000ver6.spellings_attestations_xref
CREATE TABLE IF NOT EXISTS `spellings_attestations_xref` (
  `spellings_attestations_xref_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `attestations_id` int(11) DEFAULT NULL COMMENT 'ID of the attestation',
  `spellings_id` int(11) DEFAULT NULL COMMENT 'ID of the spelling',
  `classifier` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Gardiner codes of classifier(s) standing after the name in the inscription',
  `epithet_mdc` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'An epithet (Beiwort) characterizing the age or the gender of the person, which stands after the name, in JSesh-compatible MdC codes',
  PRIMARY KEY (`spellings_attestations_xref_id`),
  KEY `spellings_attestations_xref-spellings_idx` (`spellings_id`),
  KEY `spellings_attestations_xref-persons_idx` (`attestations_id`),
  CONSTRAINT `spellings_attestations_xref-persons` FOREIGN KEY (`attestations_id`) REFERENCES `attestations` (`attestations_id`),
  CONSTRAINT `spellings_attestations_xref-spellings` FOREIGN KEY (`spellings_id`) REFERENCES `spellings` (`spellings_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 15__  \nEach record in this table represents a link between an attestation of a person and a spelling. When a person bears a double name in a particular source, two records are created in `spellings_attestations_xref`, one for the first name and one for the second name. When a person is attested on the same monuments with the same name in two different spellings, two records are created in  `spellings_attestations_xref`, one for the first name, and one for the second name. \n';

-- Dumping data for table www10000ver6.spellings_attestations_xref: ~61.635 rows (approximately)
INSERT INTO `spellings_attestations_xref` (`spellings_attestations_xref_id`, `date_created`, `date_changed`, `attestations_id`, `spellings_id`, `classifier`, `epithet_mdc`) VALUES
	(125829120, '2022-01-12', '2022-01-12', 67108880, 243269891, '-', NULL),
	(125835127, '2022-01-12', '2022-01-12', 67108878, 243271541, 'A52', NULL),
	(125835128, '2022-01-12', '2022-01-12', 67109681, 243271544, '-', NULL),
	(125835129, '2022-01-12', '2022-01-12', 67108882, 243271539, '-', NULL),
	(125835130, '2022-01-12', '2022-01-12', 67108886, 243271545, '-', NULL),
	(125835131, '2022-01-12', '2022-01-12', 67108888, 243269962, '-', NULL),
	(125835132, '2022-01-12', '2022-01-12', 67108890, 243271807, '-', NULL),
	(125835133, '2022-01-12', '2022-01-12', 67108892, 243271808, '-', NULL),
	(125836632, '2022-01-12', '2022-01-12', 67133029, 243270127, NULL, NULL),
	(125836633, '2022-01-12', '2022-01-12', 67133029, 243272603, NULL, NULL),
	(125836634, '2022-01-12', '2022-01-12', 67133031, 243272604, NULL, NULL);
INSERT INTO `spellings_attestations_xref` (`spellings_attestations_xref_id`, `date_created`, `date_changed`, `attestations_id`, `spellings_id`, `classifier`, `epithet_mdc`) VALUES
	(125857918, '2022-01-12', '2022-01-12', 67117854, 243277338, '-', NULL),
	(125857919, '2022-01-12', '2022-01-12', 67117854, 243274280, '-', NULL),
	(125857920, '2022-01-12', '2022-01-12', 67120340, 243281109, '-', NULL),
	(125857921, '2022-01-12', '2022-01-12', 67117854, 243270912, '-', NULL),
	(125857922, '2022-01-12', '2022-01-12', 67117854, 243279824, '-', NULL),
	(125857923, '2022-01-12', '2022-01-12', 67120340, 243271687, '-', NULL),
	(125857924, '2022-01-12', '2022-01-12', 67117854, 243270479, '-', NULL);
INSERT INTO `spellings_attestations_xref` (`spellings_attestations_xref_id`, `date_created`, `date_changed`, `attestations_id`, `spellings_id`, `classifier`, `epithet_mdc`) VALUES
	(125880155, '2024-08-16', '2024-08-16', 67171516, 243289983, '-', NULL),
	(125880156, '2024-08-16', '2024-08-16', 67180221, 243285146, 'A1', NULL);

-- Dumping structure for table www10000ver6.spouses_temp
CREATE TABLE IF NOT EXISTS `spouses_temp` (
  `first_id` int(11) NOT NULL,
  `second_id` int(11) NOT NULL,
  PRIMARY KEY (`first_id`,`second_id`),
  KEY `first_id` (`first_id`),
  KEY `second_id` (`second_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='A table generated by the spouses_temp_calc procedure that contains Spouse-Spouse pairs from `attestations` and `persons`. ';

-- Dumping data for table www10000ver6.spouses_temp: ~8.140 rows (approximately)

-- Dumping structure for procedure www10000ver6.spouses_temp_calc
DELIMITER //
CREATE PROCEDURE `spouses_temp_calc`()
    MODIFIES SQL DATA
BEGIN

DELETE from spouses_temp;

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT subject_id, object_id
FROM bonds
WHERE predicate="SpouseOf" AND EXISTS(SELECT * FROM spouses_temp WHERE first_id=subject_id AND second_id=object_id  ) = 0;

INSERT INTO spouses_temp ( second_id,  first_id)
SELECT DISTINCT subject_id, object_id
FROM bonds
WHERE predicate="SpouseOf" AND EXISTS(SELECT * FROM spouses_temp WHERE second_id=subject_id AND first_id=object_id  ) = 0;

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT subject_id, object_id
FROM persons_bonds
WHERE predicate="SpouseOf" AND EXISTS(SELECT * FROM spouses_temp WHERE first_id=subject_id AND second_id=object_id  ) = 0;

INSERT INTO spouses_temp ( second_id,  first_id)
SELECT DISTINCT subject_id, object_id
FROM persons_bonds
WHERE predicate="SpouseOf" AND EXISTS(SELECT * FROM spouses_temp WHERE second_id=subject_id AND first_id=object_id  ) = 0;

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT children_temp.parent_id, children_temp_1.parent_id
FROM ((children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.child_id = children_temp_1.child_id) INNER JOIN attestations AS attestations_1 ON children_temp_1.parent_id = attestations_1.attestations_id) INNER JOIN attestations ON children_temp.parent_id = attestations.attestations_id
WHERE (((attestations.gender)="m") AND ((attestations_1.gender)="f")) AND ( EXISTS(SELECT * FROM spouses_temp WHERE first_id=children_temp.parent_id AND second_id=children_temp_1.parent_id) = 0);

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT children_temp.parent_id, children_temp_1.parent_id
FROM ((children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.child_id = children_temp_1.child_id) INNER JOIN attestations AS attestations_1 ON children_temp_1.parent_id = attestations_1.attestations_id) INNER JOIN attestations ON children_temp.parent_id = attestations.attestations_id
WHERE (((attestations.gender)="f") AND ((attestations_1.gender)="m")) AND (EXISTS(SELECT * FROM spouses_temp WHERE first_id=children_temp.parent_id AND second_id=children_temp_1.parent_id) = 0);

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT children_temp.parent_id, children_temp_1.parent_id
FROM ((children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.child_id = children_temp_1.child_id) INNER JOIN persons AS persons_1 ON children_temp_1.parent_id = persons_1.persons_id) INNER JOIN persons ON children_temp.parent_id = persons.persons_id
WHERE (((persons.gender)="m") AND ((persons_1.gender)="f")) AND ( EXISTS(SELECT * FROM spouses_temp WHERE first_id=children_temp.parent_id AND second_id=children_temp_1.parent_id) = 0);

INSERT INTO spouses_temp ( first_id, second_id )
SELECT DISTINCT children_temp.parent_id, children_temp_1.parent_id
FROM ((children_temp INNER JOIN children_temp AS children_temp_1 ON children_temp.child_id = children_temp_1.child_id) INNER JOIN persons AS persons_1 ON children_temp_1.parent_id = persons_1.persons_id) INNER JOIN persons ON children_temp.parent_id = persons.persons_id
WHERE (((persons.gender)="f") AND ((persons_1.gender)="m")) AND (EXISTS(SELECT * FROM spouses_temp WHERE first_id=children_temp.parent_id AND second_id=children_temp_1.parent_id) = 0);

INSERT INTO children_temp ( child_id, parent_id ) SELECT children_temp.child_id, spouses_temp.second_id FROM spouses_temp INNER JOIN children_temp ON spouses_temp.first_id = children_temp.parent_id WHERE (((Exists (SELECT * FROM children_temp WHERE child_id=children_temp.child_id AND parent_id=spouses_temp.second_id ))=0) AND (((SELECT count( second_ID)  FROM spouses_temp as st where st.first_id = spouses_temp.first_id))=1));

END//
DELIMITER ;

-- Dumping structure for function www10000ver6.table_id_from_id
DELIMITER //
CREATE FUNCTION `table_id_from_id`(`id` INT
) RETURNS int(11)
    DETERMINISTIC
BEGIN

RETURN CAST((id & 0x1F800000) >> 23 AS SIGNED);

END//
DELIMITER ;

-- Dumping structure for function www10000ver6.table_id_from_name
DELIMITER //
CREATE FUNCTION `table_id_from_name`(`table_name` VARCHAR(255)
) RETURNS int(11)
    DETERMINISTIC
    COMMENT 'returns table_id based on table name'
BEGIN
DECLARE result INT;

CASE
WHEN table_name =  "thesauri" THEN SET result = 0;
WHEN table_name =  "criteria" THEN SET result = 14;
WHEN table_name =  "publications" THEN SET result = 2;
WHEN table_name =  "biblio_refs" THEN SET result = 7;
WHEN table_name =  "inscriptions" THEN SET result = 4;
WHEN table_name =  "find_groups" THEN SET result = 23;
WHEN table_name =  "workshops" THEN SET result = 20;
WHEN table_name =  "inscriptions_workshops_xref" THEN SET result = 21;
WHEN table_name =  "places" THEN SET result = 22;
WHEN table_name =  "inv_nos" THEN SET result = 25;
WHEN table_name =  "collections" THEN SET result = 26;
WHEN table_name =  "attestations" THEN SET result = 8;
WHEN table_name =  "spellings_attestations_xref" THEN SET result = 15;
WHEN table_name =  "persons_attestations_xref" THEN SET result = 1;
WHEN table_name =  "persons" THEN SET result = 27;
WHEN table_name =  "titles_att" THEN SET result = 28;
WHEN table_name =  "titles" THEN SET result = 5;
WHEN table_name =  "spellings" THEN SET result = 29;
WHEN table_name =  "alternative_readings" THEN SET result = 9;
WHEN table_name =  "personal_names" THEN SET result = 17;
WHEN table_name =  "name_types" THEN SET result = 30;
WHEN table_name =  "names_types_xref" THEN SET result = 31;
WHEN table_name =  "bonds" THEN SET result = 24;
WHEN table_name =  "persons_bonds" THEN SET result = 11;
WHEN table_name =  "title_relations" THEN SET result = 3;
WHEN table_name =  "objects_inscriptions_xref" THEN SET result = 12;
WHEN table_name =  "objects" THEN SET result = 10;

ELSE SET result = -1;
END CASE;

RETURN result;
END//
DELIMITER ;

-- Dumping structure for function www10000ver6.table_name_from_id
DELIMITER //
CREATE FUNCTION `table_name_from_id`(`table_id` INT
) RETURNS varchar(255) CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci
    DETERMINISTIC
    COMMENT 'Returns table name based on table_id'
BEGIN
DECLARE result VARCHAR(255);
CASE
WHEN table_id = 0 THEN SET result = "thesauri" ;
WHEN table_id = 14 THEN SET result = "criteria" ;
WHEN table_id = 2 THEN SET result = "publications";
WHEN table_id = 4 THEN SET result = "inscriptions";
WHEN table_id = 23 THEN SET result = "find_groups";
WHEN table_id = 20 THEN SET result = "workshops";
WHEN table_id = 21 THEN SET result = "inscriptions_workshops_xref";
WHEN table_id = 22 THEN SET result = "places";
WHEN table_id = 25 THEN SET result = "inv_nos";
WHEN table_id = 26 THEN SET result = "collections";
WHEN table_id = 8 THEN SET result = "attestations";
WHEN table_id = 15 THEN SET result = "spellings_attestations_xref";
WHEN table_id = 1 THEN SET result = "persons_attestations_xref";
WHEN table_id = 27 THEN SET result = "persons";
WHEN table_id = 28 THEN SET result = "titles_att";
WHEN table_id = 5 THEN SET result = "titles";
WHEN table_id = 29 THEN SET result = "spellings";
WHEN table_id = 9 THEN SET result = "alternative_readings";
WHEN table_id = 17 THEN SET result = "personal_names";
WHEN table_id = 30 THEN SET result = "name_types";
WHEN table_id = 31 THEN SET result = "names_types_xref";
WHEN table_id = 24 THEN SET result = "bonds";
WHEN table_id = 11 THEN SET result = "persons_bonds";
WHEN table_id = 3 THEN SET result = "title_relations";
WHEN table_id = 10 THEN SET result = "objects";
WHEN table_id = 12 THEN SET result = "objects_inscriptions_xref";

ELSE SET result = "";
END CASE;
RETURN result;
END//
DELIMITER ;

-- Dumping structure for table www10000ver6.thesauri
CREATE TABLE IF NOT EXISTS `thesauri` (
  `thesauri_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `thesaurus` int(11) DEFAULT NULL COMMENT 'The handle of the thesaurus to which this record belongs. Under thesaurus=0 all thesauri represented in this table are listed with the keys to the thesaurus field stored in sort_value.',
  `parent` int(11) DEFAULT NULL COMMENT 'The thesauri_id of the superordinate thesaurus entry',
  `sort_value` int(11) DEFAULT NULL COMMENT 'The value used for sorting entries within a thesaurus',
  `item_name` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The textual value of the thesaurus entry',
  `external_key` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The key of the corresponding thesaurus entry in a standard external thesaurus (such as the [THOT](http://thot.philo.ulg.ac.be/index.html) project) ',
  `explanation` varchar(4000) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The meaning of the thesaurus entry',
  `sort_date_range_start` int(11) DEFAULT NULL COMMENT 'The start of the date range for the entries in the dating thesaurus (thesaurus 5) (a negative integer value corresponding to a year BC, used for sorting purposes) ',
  `sort_date_range_end` int(11) DEFAULT NULL COMMENT 'The end of the date range for the entries in the dating thesaurus (thesaurus 5) (a negative integer value corresponding to a year BC, used for sorting purposes)',
  PRIMARY KEY (`thesauri_id`),
  UNIQUE KEY `item_name_UNIQUE` (`item_name`),
  KEY `thesaurus` (`thesaurus`),
  KEY `parent` (`parent`),
  KEY `sort_value` (`sort_value`),
  KEY `item_name` (`item_name`),
  KEY `sort_date_range_start` (`sort_date_range_start`),
  KEY `sort_date_range_end` (`sort_date_range_end`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 0__  \nThis is a supporting table containing keys and values of self-developed and third-party thesauri used in the database.';

-- Dumping data for table www10000ver6.thesauri: ~561 rows (approximately)

-- Dumping structure for table www10000ver6.titles
CREATE TABLE IF NOT EXISTS `titles` (
  `titles_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `title` varchar(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin DEFAULT NULL COMMENT 'Transliterated title in lowercase unicode',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for sorting in the `title` column ',
  `title_search` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Generated sort value for searching in the `title` column',
  `translation_en` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'English translation of the title',
  `translation_de` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'German translation of the title',
  `gender` char(4) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Gender of persons bearing the title ("m", "f", or "both")',
  `tla` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in the [Thesaurus Linguae Aegyptiae](http://aaew.bbaw.de/tla/servlet/TlaLogin), separated by semicolons',
  `hannig` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in R. Hannig, *Ägyptisches Wörterbuch II: Mittleres Reich und Zweite Zwischenzeit*, separated by semicolons',
  `hannig_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Temporary field with the `hannig` number converted for natural sort',
  `ward_fischer` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in Ward, Index of Egyptian Administrative and Religious Titles of the Middle Kingdom and Fischer, Egyptian Titles of the Middle Kingdom. A Supplement to Wm. Ward''s Index',
  `ward_fischer_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Temporary field with the `ward_fischer` number converted for natural sort',
  `taylor` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in Taylor, An Index of Male Non-Royal Egyptian Titles, Epithets and Phrases of the 18th Dynasty',
  `taylor_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Temporary field with the `taylor` number converted for natural sort',
  `ayedi` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'List of corresponding lemma numbers in al-Ayedi, Index of Egyptian administrative, religious and military titles of the New Kingdom',
  `ayedi_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Temporary field with the `ayedi` number converted for natural sort',
  `usage_area` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the region where the title was predominantly used',
  `usage_area_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `usage_area`',
  `usage_area_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_area`',
  `usage_period` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period when the title was predominantly used in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)*',
  `usage_period_sort` int(11) DEFAULT NULL COMMENT 'The sort value of the period to which the title can be dated  ',
  `usage_period_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Explanatory notes and bibliographic references to the `usage_period`',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the title',
  PRIMARY KEY (`titles_id`),
  KEY `title` (`title`),
  KEY `tla` (`tla`),
  KEY `hannig` (`hannig`),
  KEY `title_sort` (`title_sort`),
  KEY `ward_fischer` (`ward_fischer`),
  KEY `ward_fischer_sort` (`ward_fischer_sort`),
  KEY `hannig_sort` (`hannig_sort`),
  KEY `title_search` (`title_search`),
  KEY `translation_en` (`translation_en`(191)),
  KEY `translation_de` (`translation_de`(191)),
  KEY `gender` (`gender`),
  KEY `usage_area` (`usage_area`),
  KEY `usage_period` (`usage_period`),
  KEY `taylor_idx` (`taylor`),
  KEY `taylor_sort_idx` (`taylor_sort`),
  KEY `ayedi_idx` (`ayedi`),
  KEY `ayedi_sort_idx` (`ayedi_sort`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 5__  \nEach record in this table represents an Egyptian title.  \n*Equivalent: entries in* W. A. Ward, *Index of Egyptian Administrative and Religious Titles of the Middle Kingdom*   \n*Note:* The numbers of the title in W. A. Ward, *Index of Egyptian Administrative and Religious Titles* and H. G. Fischer, *Supplement* are entered using `biblio_refs`';

-- Dumping data for table www10000ver6.titles: ~4.388 rows (approximately)
INSERT INTO `titles` (`titles_id`, `date_created`, `date_changed`, `title`, `title_sort`, `title_search`, `translation_en`, `translation_de`, `gender`, `tla`, `hannig`, `hannig_sort`, `ward_fischer`, `ward_fischer_sort`, `taylor`, `taylor_sort`, `ayedi`, `ayedi_sort`, `usage_area`, `usage_area_sort`, `usage_area_note`, `usage_period`, `usage_period_sort`, `usage_period_note`, `note`) VALUES
	(41943040, '2018-09-14', '2024-08-16', 'ḫtm.w-bj.tj', 'muh.d eb.ub', 'muhd ebub', 'sealbearer of the bjtj-king', NULL, 'm', '851316', '24632', '0024632', '1472', '0001472', '1826', '0001826', '1566', '0001566', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943045, '2018-09-14', '2024-08-16', 'smr-wꜥ.tj', 'phj dc.ub', 'phj dcub', 'sole (king\'s) friend', NULL, 'm', '400142', '28128', '0028128', '1299', '0001299', '1973', '0001973', '1675', '0001675', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943046, '2018-09-14', '2024-08-16', 'nb.t pr', 'ie.u fj', 'ieu fj', 'lady of the household', NULL, 'f', '82090', '15286', '0015286', '823', '0000823', NULL, NULL, '993', '0000993', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943047, '2018-09-14', '2024-08-16', 'jr.j.t-pꜥ.t', 'bj.b.u fc.u', 'bjbu fcu', 'iritpat, member of the pat (fem.)', 'Fürstin', 'f', '94070', '3121', '0003121', '857', '0000857', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943052, '2018-09-14', '2024-08-16', 'jr.j-pꜥ.t', 'bj.b fc.u', 'bjb fcu', 'iripat, member of the pat (masc.) (rank title)', NULL, 'm', '94060', '3108', '0003108', '850', '0000850', '1319', '0001319', '1010', '0001010', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943053, '2018-09-14', '2024-08-16', 'ḥꜣ.tj-ꜥ', 'la.ub c', 'laub c', 'governor', NULL, 'm', '100520', '19491; 19500', '0019491; 0019500', '864; 884', '0000864; 0000884', '1381', '0001381', '1062', '0001062', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943131, '2021-08-14', '2024-08-16', 'jm.j-rꜣ ꜥb.w wḥm.w š.w.t nšm.w.t', 'bh.b ja ce.d dlh.d q.d.u iqh.d.u', 'bhb ja ced dlhd qdu iqhdu', 'overseer of horned, hoofed, feathered and scaled animals', NULL, 'm', '400145', NULL, NULL, '64', '0000064', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943174, '2018-09-14', '2024-08-16', 'sš', 'pq', 'pq', 'scribe', NULL, 'm', '550055', '30081', '0030081', '1346', '0001346', '2025', '0002025', '1716', '0001716', NULL, NULL, NULL, NULL, NULL, NULL, 'The translation is an Egyptological convention. @16787065 advocated a more sensible translation "secretary".'),
	(41943198, '2021-08-14', '2021-08-14', 'jdn.w n jm.j-rꜣ ḫtm.t', 'bwi.d i bh.b ja muh.u', 'bwid i bhb ja muhu', 'deputy treasurer', NULL, 'm', '550048', NULL, NULL, '576; 457', '0000576; 0000457', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943208, '2018-09-14', '2018-09-14', 'jm.j-ḫt', 'bh.b mu', 'bhb mu', 'security official', NULL, 'm', '25740', '2393', '0002393', '429; 431; 821', '0000429; 0000431; 0000821', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943209, '2018-09-14', '2021-08-14', 'sꜣ-pr.w', 'pa fj.d', 'pa fjd', 'estate-guard', NULL, 'm', '855949', '25683', '0025683', '1244; 629', '0001244; 0000629', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943225, '2018-09-14', '2024-08-16', 'jm.j-rꜣ gs-pr', 'bh.b ja tp fj', 'bhb ja tp fj', 'overseer of gs-pr', NULL, 'm', '450633', '2340', '0002340', '411', '0000411', '541', '0000541', '519', '0000519', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943232, '2018-09-14', '2024-08-16', 'sms.w hꜣ.jj.t', 'php.d ka.bb.u', 'phpd kabbu', 'elder of the portal', NULL, 'm', '850057', '28200', '0028200', '1309', '0001309', '1985', '0001985', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943236, '2018-09-14', '2021-08-14', 'ꜣṯ.w ꜥꜣ n njw.t', 'av.d ca i ibd.u', 'avd ca i ibdu', 'commander-in-chief of the city regiment', 'großer Kommandant des Stadtregiments', 'm', '850404', '544', '0000544', '695; 696', '0000695; 0000696', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943424, '2018-09-14', '2024-08-16', 'jm.j-rꜣ ꜣḥ.w.t', 'bh.b ja al.d.u', 'bhb ja aldu', 'overseer of fields', 'Vorsteher der Äcker', 'm', '600553', '1793', '0001793', '29', '0000029', '79', '0000079', '9', '0000009', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41943477, '2018-09-14', '2021-08-14', 'ḥr.j ḫꜣw.t n Jmn', 'lj.b mad.u i bhi', 'ljb madu i bhi', 'master of the altar of Amun', NULL, 'm', NULL, '48866', '0048866', '1089', '0001089', NULL, NULL, NULL, NULL, 'Thebes', 2573, NULL, NULL, NULL, NULL, NULL),
	(41943481, '2021-08-14', '2024-08-16', 'jm.j-rꜣ kꜣ.t nb.t n.t nsw', 'bh.b ja sa.u ie.u i.u ipd', 'bhb ja sau ieu iu ipd', 'overseer of all work of the king', NULL, 'm', '401164', NULL, NULL, '401', '0000401', '509', '0000509', '496; 500; 501', '0000496; 0000500; 0000501', NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41944337, '2021-08-14', '2024-08-16', 'smr-wꜥ.tj n mr.w.t', 'phj dc.ub i hj.d.u', 'phj dcub i hjdu', NULL, NULL, 'm', NULL, '28129', '0028129', NULL, NULL, '1974', '0001974', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
	(41945599, '2022-01-12', '2024-08-16', 'ḥr.j-sštꜣ m rꜣ.w-pr.w', 'lj.b pqua h ja.d fj.d', 'ljb pqua h jad fjd', 'master of secrets in temples', NULL, 'm', NULL, '48656', '0048656', NULL, NULL, '1624', '0001624', '1398', '0001398', NULL, NULL, NULL, NULL, NULL, NULL, 'cf. @41945156');

-- Dumping structure for table www10000ver6.titles_att
CREATE TABLE IF NOT EXISTS `titles_att` (
  `titles_att_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `titles_id` int(11) DEFAULT NULL,
  `attestations_id` int(11) DEFAULT NULL COMMENT 'ID of the attestation of a person bearing a title',
  `sequence_number` int(11) DEFAULT NULL COMMENT 'Sequence number of the title in the title string',
  `spelling` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'Optional: the spelling of the title in JSesh-compatible MdC codes',
  PRIMARY KEY (`titles_att_id`),
  KEY `titles_att-title_idx` (`titles_id`),
  KEY `titles_att-attestations_idx` (`attestations_id`),
  KEY `sequence_number_idx` (`sequence_number`),
  CONSTRAINT `titles_att-attestations` FOREIGN KEY (`attestations_id`) REFERENCES `attestations` (`attestations_id`),
  CONSTRAINT `titles_att-title` FOREIGN KEY (`titles_id`) REFERENCES `titles` (`titles_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 28__  \nEach record in this table represents an attestation of a title in a string of titles in an inscription.';

-- Dumping data for table www10000ver6.titles_att: ~39.425 rows (approximately)
INSERT INTO `titles_att` (`titles_att_id`, `date_created`, `date_changed`, `titles_id`, `attestations_id`, `sequence_number`, `spelling`) VALUES
	(234882861, '2021-08-14', '2021-08-14', 41943477, 67108882, 1, NULL),
	(234882862, '2021-08-14', '2021-08-14', 41943232, 67108886, 1, NULL),
	(234882863, '2021-08-14', '2021-08-14', 41943236, 67108888, 1, NULL),
	(234882864, '2021-08-14', '2021-08-14', 41943208, 67108890, 1, NULL),
	(234882865, '2021-08-14', '2021-08-14', 41943209, 67108890, 2, NULL),
	(234882866, '2021-08-14', '2021-08-14', 41943208, 67108892, 1, NULL),
	(234882867, '2021-08-14', '2021-08-14', 41943209, 67108892, 2, NULL);
INSERT INTO `titles_att` (`titles_att_id`, `date_created`, `date_changed`, `titles_id`, `attestations_id`, `sequence_number`, `spelling`) VALUES
	(234907830, '2022-01-12', '2022-01-12', 41943047, 67108880, 1, NULL),
	(234908710, '2022-01-12', '2022-01-12', 41943052, 67117854, 1, NULL),
	(234908711, '2022-01-12', '2022-01-12', 41943053, 67117854, 2, NULL),
	(234908712, '2022-01-12', '2022-01-12', 41943040, 67117854, 3, NULL),
	(234908713, '2022-01-12', '2022-01-12', 41943045, 67117854, 4, NULL),
	(234908714, '2022-01-12', '2022-01-12', 41944337, 67117854, 5, NULL),
	(234908715, '2022-01-12', '2022-01-12', 41945599, 67117854, 6, NULL),
	(234908716, '2022-01-12', '2022-01-12', 41943481, 67117854, 7, NULL),
	(234908717, '2022-01-12', '2022-01-12', 41943131, 67117854, 8, NULL),
	(234908718, '2022-01-12', '2022-01-12', 41943225, 67117854, 9, NULL),
	(234908719, '2022-01-12', '2022-01-12', 41943198, 67117854, 10, NULL);
INSERT INTO `titles_att` (`titles_att_id`, `date_created`, `date_changed`, `titles_id`, `attestations_id`, `sequence_number`, `spelling`) VALUES
	(234919263, '2024-08-16', '2024-08-16', 41943040, 67108878, 1, NULL),
	(234919264, '2024-08-16', '2024-08-16', 41943424, 67108878, 2, 'ns&N21:Z2-'),
	(234919265, '2024-08-16', '2024-08-16', 41943046, 67109681, 1, 'nb t:pr'),
	(234921638, '2024-08-16', '2024-08-16', 41943174, 67180221, 1, NULL);

-- Dumping structure for table www10000ver6.title_relations
CREATE TABLE IF NOT EXISTS `title_relations` (
  `title_relations_id` int(11) NOT NULL COMMENT 'Unique record ID, primary key',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `subject_id` int(11) DEFAULT NULL COMMENT '`titles_id` of the record in `titles` corresponding to the subject of the statement ',
  `predicate` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The relation of the title with the `subject_id` to the title with the `object_id` ',
  `object_id` int(11) DEFAULT NULL COMMENT '`titles_id` of the record in `titles` corresponding to the object of the statement',
  PRIMARY KEY (`title_relations_id`),
  KEY `subject_id` (`subject_id`),
  KEY `predicate` (`predicate`),
  KEY `object_id` (`object_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='The table describes relations between the titles';

-- Dumping data for table www10000ver6.title_relations: ~4.070 rows (approximately)

-- Dumping structure for table www10000ver6.workshops
CREATE TABLE IF NOT EXISTS `workshops` (
  `workshops_id` int(11) NOT NULL COMMENT 'Unique record ID',
  `date_created` date DEFAULT NULL COMMENT 'Date when the record was created in the published version of the database',
  `date_changed` date DEFAULT NULL COMMENT 'Date when the last change to the record was published',
  `title` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The title under which the workshop is referred to in the database',
  `title_sort` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '`title` converted for natural sort',
  `production_place` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `place_name` of the record in the table `places` corresponding to the place where the objects should have been produced',
  `production_place_sort` int(11) DEFAULT NULL COMMENT 'The `latitude` of the record in the table `places` corresponding to the `production_place`',
  `production_place_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `production_place` with relevant bibliographical references whenever possible ',
  `dating` varchar(191) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The `item_name` of the period to which the workshop can be dated in the dating thesaurus (thesaurus 5), *loosely based on a subset of the [THOT Dates and dating systems thesaurus](http://thot.philo.ulg.ac.be/concept/thot-114)* ',
  `dating_sort_start` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_start` of the period to which the workshop can be dated in the dating thesaurus ',
  `dating_sort_end` int(11) DEFAULT NULL COMMENT 'The `sort_date_range_end` of the period to which the workshop can be dated in the dating thesaurus',
  `dating_note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'The reasoning behind the `dating`  ',
  `note` text COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'General notes related to the workshop',
  PRIMARY KEY (`workshops_id`),
  KEY `title` (`title`),
  KEY `production_place` (`production_place`),
  KEY `dating` (`dating`),
  KEY `title_sort` (`title_sort`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='__table_id: 20__  \nEach record in this table represents a workshop producing inscribed objects that was discussed in scholarly literature. In other words, it represents a group of objects set off by several artistic and/or palaeographic peculiarities, which allow surmising that the objects were produced at the same place and within the same period.   \n';

-- Dumping data for table www10000ver6.workshops: ~83 rows (approximately)

-- Dumping structure for trigger www10000ver6.alternative_readings_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `alternative_readings_BEFORE_INSERT` BEFORE INSERT ON `alternative_readings` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.alternative_readings_id, 0) = 0 THEN 
	SET NEW.alternative_readings_id = make_id(table_id_from_name("alternative_readings"),(SELECT MAX(record_id_from_id(alternative_readings_id)) + 1 FROM alternative_readings));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.attestations_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `attestations_BEFORE_INSERT` BEFORE INSERT ON `attestations` FOR EACH ROW BEGIN
SET NEW.title_string_sort = sort_transl(NEW.title_string);
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.title_string_search = search_transl(NEW.title_string);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
IF  IFNULL(  NEW.attestations_id, 0) = 0 THEN 
	SET NEW.attestations_id = make_id(table_id_from_name("attestations"),(SELECT MAX(record_id_from_id(attestations_id)) + 1 FROM attestations));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.attestations_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `attestations_before_update` BEFORE UPDATE ON `attestations` FOR EACH ROW BEGIN
SET NEW.title_string_sort = sort_transl(NEW.title_string);
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.title_string_search = search_transl(NEW.title_string);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.biblio_refs_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `biblio_refs_BEFORE_INSERT` BEFORE INSERT ON `biblio_refs` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.biblio_refs_id, 0) = 0 THEN 
	SET NEW.biblio_refs_id = make_id(table_id_from_name("biblio_refs"),(SELECT MAX(record_id_from_id(biblio_refs_id)) + 1 FROM biblio_refs));
END IF;
SET NEW.order_value = biblio_refs_order(NEW.reference_type, NEW.source_id);

SET NEW.pages_sort = natural_sort_format(NEW.pages,7, "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.biblio_refs_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `biblio_refs_before_update` BEFORE UPDATE ON `biblio_refs` FOR EACH ROW BEGIN
SET NEW.order_value = biblio_refs_order(NEW.reference_type, NEW.source_id);
SET NEW.pages_sort = natural_sort_format(NEW.pages,7, "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.bonds_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `bonds_BEFORE_INSERT` BEFORE INSERT ON `bonds` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.bonds_id, 0) = 0 THEN 
	SET NEW.bonds_id = make_id(table_id_from_name("bonds"),(SELECT MAX(record_id_from_id(bonds_id)) + 1 FROM bonds));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.collections_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `collections_BEFORE_INSERT` BEFORE INSERT ON `collections` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.collections_id, 0) = 0 THEN 
	SET NEW.collections_id = make_id(table_id_from_name("collections"),(SELECT MAX(record_id_from_id(collections_id)) + 1 FROM collections));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.criteria_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `criteria_BEFORE_INSERT` BEFORE INSERT ON `criteria` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.criteria_id, 0) = 0 THEN 
	SET NEW.criteria_id = make_id(table_id_from_name("criteria"),(SELECT MAX(record_id_from_id(criteria_id)) + 1 FROM criteria));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.find_groups_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `find_groups_before_insert` BEFORE INSERT ON `find_groups` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.find_groups_id, 0) = 0 THEN 
	SET NEW.find_groups_id = make_id(table_id_from_name("find_groups"),(SELECT MAX(record_id_from_id(find_groups_id)) + 1 FROM find_groups));
END IF;

SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.inscriptions_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `inscriptions_before_insert` BEFORE INSERT ON `inscriptions` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.inscriptions_id, 0) = 0 THEN 
	SET NEW.inscriptions_id = make_id(table_id_from_name("inscriptions"),(SELECT MAX(record_id_from_id(inscriptions_id)) + 1 FROM inscriptions));
END IF;
	SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
	SET NEW.origin_sort = (SELECT latitude from places where place_name = NEW.origin);
	SET NEW.dating_sort_start = (SELECT sort_date_range_start from thesauri where item_name = NEW.dating);
	SET NEW.dating_sort_end = (SELECT sort_date_range_end from thesauri where item_name = NEW.dating);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.inscriptions_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `inscriptions_before_update` BEFORE UPDATE ON `inscriptions` FOR EACH ROW BEGIN
	SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
	SET NEW.origin_sort = (SELECT latitude from places where place_name = NEW.origin);
	SET NEW.dating_sort_start = (SELECT sort_date_range_start from thesauri where item_name = NEW.dating);
	SET NEW.dating_sort_end = (SELECT sort_date_range_end from thesauri where item_name = NEW.dating);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.inscriptions_workshops_xref_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `inscriptions_workshops_xref_BEFORE_INSERT` BEFORE INSERT ON `inscriptions_workshops_xref` FOR EACH ROW BEGIN
IF  IFNULL(NEW.inscriptions_workshops_xref_id, 0) = 0 THEN 
	SET NEW.inscriptions_workshops_xref_id = make_id(table_id_from_name("inscriptions_workshops_xref"),(SELECT MAX(record_id_from_id(inscriptions_workshops_xref_id)) + 1 FROM inscriptions_workshops_xref));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.inv_nos_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `inv_nos_BEFORE_INSERT` BEFORE INSERT ON `inv_nos` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.inv_nos_id, 0) = 0 THEN 
	SET NEW.inv_nos_id = make_id(table_id_from_name("inv_nos"),(SELECT MAX(record_id_from_id(inv_nos_id)) + 1 FROM inv_nos));
END IF;

SET NEW.inv_no_sort = natural_sort_format(NEW.inv_no,7, "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.inv_nos_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `inv_nos_before_update` BEFORE UPDATE ON `inv_nos` FOR EACH ROW BEGIN
SET NEW.inv_no_sort = natural_sort_format(NEW.inv_no,7, "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.names_types_xref_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `names_types_xref_BEFORE_INSERT` BEFORE INSERT ON `names_types_xref` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.names_types_xref_id, 0) = 0 THEN 
	SET NEW.names_types_xref_id = make_id(table_id_from_name("names_types_xref"),(SELECT MAX(record_id_from_id(names_types_xref_id)) + 1 FROM names_types_xref));
END IF;

END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.name_types_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `name_types_BEFORE_INSERT` BEFORE INSERT ON `name_types` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.name_types_id, 0) = 0 THEN 
	SET NEW.name_types_id = make_id(table_id_from_name("name_types"),(SELECT MAX(record_id_from_id(name_types_id)) + 1 FROM name_types));
END IF;
SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);
SET NEW.title_sort = sort_mixed(NEW.title_raw);
SET NEW.title = REPLACE(NEW.title_raw, "#", "");
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.name_types_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `name_types_before_update` BEFORE UPDATE ON `name_types` FOR EACH ROW BEGIN
SET NEW.title_sort = sort_mixed(NEW.title_raw);
SET NEW.title = REPLACE(NEW.title_raw, "#", "");
SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.objects_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `objects_before_insert` BEFORE INSERT ON `objects` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.objects_id, 0) = 0 THEN 
	SET NEW.objects_id = make_id(table_id_from_name("objects"),(SELECT MAX(record_id_from_id(objects_id)) + 1 FROM objects));
END IF;
	SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
	SET NEW.provenance_sort = (SELECT latitude from places where place_name = NEW.provenance);
	SET NEW.installation_place_sort = (SELECT latitude from places where place_name = NEW.installation_place);
	SET NEW.production_place_sort = (SELECT latitude from places where place_name = NEW.production_place);
UPDATE inscriptions INNER JOIN objects_inscriptions_xref ON inscriptions.inscriptions_id = objects_inscriptions_xref.inscriptions_id 
SET inst_prov_temp = COALESCE(NEW.installation_place, NEW.provenance), 
inst_prov_temp_sort = COALESCE(NEW.installation_place_sort , NEW.provenance_sort),
orig_prod_temp = COALESCE(inscriptions.origin, NEW.production_place ), 
orig_prod_temp_sort = COALESCE(inscriptions.origin_sort, NEW.production_place)
 WHERE objects_inscriptions_xref.objects_id = NEW.objects_id;  
 
UPDATE inscriptions INNER JOIN objects_inscriptions_xref ON inscriptions.inscriptions_id = objects_inscriptions_xref.inscriptions_id 
SET inscriptions.region_temp = COALESCE(inscriptions.orig_prod_temp, inscriptions.inst_prov_temp),
region_temp_sort = COALESCE(inscriptions.orig_prod_temp_sort, inscriptions.inst_prov_temp_sort)
 WHERE objects_inscriptions_xref.objects_id = NEW.objects_id;  
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.objects_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `objects_before_update` BEFORE UPDATE ON `objects` FOR EACH ROW BEGIN
	SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
	SET NEW.provenance_sort = (SELECT latitude from places where place_name = NEW.provenance);
	SET NEW.installation_place_sort = (SELECT latitude from places where place_name = NEW.installation_place);
	SET NEW.production_place_sort = (SELECT latitude from places where place_name = NEW.production_place);
	UPDATE inscriptions INNER JOIN objects_inscriptions_xref ON inscriptions.inscriptions_id = objects_inscriptions_xref.inscriptions_id 
	SET inst_prov_temp = COALESCE(NEW.installation_place, NEW.provenance), 
	inst_prov_temp_sort = COALESCE(NEW.installation_place_sort , NEW.provenance_sort),
	orig_prod_temp = COALESCE(inscriptions.origin, NEW.production_place ), 
	orig_prod_temp_sort = COALESCE(inscriptions.origin_sort, NEW.production_place)
 	WHERE objects_inscriptions_xref.objects_id = NEW.objects_id;  
 
	UPDATE inscriptions INNER JOIN objects_inscriptions_xref ON inscriptions.inscriptions_id = objects_inscriptions_xref.inscriptions_id 
	SET inscriptions.region_temp = COALESCE(inscriptions.orig_prod_temp, inscriptions.inst_prov_temp),
	region_temp_sort = COALESCE(inscriptions.orig_prod_temp_sort, inscriptions.inst_prov_temp_sort)
 WHERE objects_inscriptions_xref.objects_id = NEW.objects_id;  
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.objects_inscriptions_xref_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `objects_inscriptions_xref_before_insert` BEFORE INSERT ON `objects_inscriptions_xref` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.objects_inscriptions_xref_id, 0) = 0 THEN 
	SET NEW.objects_inscriptions_xref_id = make_id(table_id_from_name("objects_inscriptions_xref"),(SELECT MAX(record_id_from_id(objects_inscriptions_xref_id)) + 1 FROM objects_inscriptions_xref));
END IF;
	UPDATE inscriptions SET inst_prov_temp = COALESCE((SELECT installation_place FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE installation_place  <> '' AND  installation_place IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ), (SELECT provenance FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE provenance  <> '' AND  provenance IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )), 
	inst_prov_temp_sort = COALESCE((SELECT installation_place_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE installation_place_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ), (SELECT provenance_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE provenance_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )),
	orig_prod_temp = COALESCE(inscriptions.origin, (SELECT production_place FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE production_place  <> '' AND  production_place IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )), 
	orig_prod_temp_sort = COALESCE(inscriptions.origin_sort, (SELECT production_place_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE production_place_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ))
 	WHERE inscriptions.inscriptions_id = NEW.inscriptions_id; 
	UPDATE inscriptions SET region_temp = COALESCE(inscriptions.orig_prod_temp, inscriptions.inst_prov_temp),
	region_temp_sort = COALESCE(inscriptions.orig_prod_temp_sort, inscriptions.inst_prov_temp_sort)
 	WHERE inscriptions.inscriptions_id = NEW.inscriptions_id;  
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.objects_inscriptions_xref_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `objects_inscriptions_xref_before_update` BEFORE UPDATE ON `objects_inscriptions_xref` FOR EACH ROW BEGIN
UPDATE inscriptions SET inst_prov_temp = COALESCE((SELECT installation_place FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE installation_place  <> '' AND  installation_place IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ), (SELECT provenance FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE provenance  <> '' AND  provenance IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )), 
inst_prov_temp_sort = COALESCE((SELECT installation_place_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE installation_place_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ), (SELECT provenance_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE provenance_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )),
orig_prod_temp = COALESCE(inscriptions.origin, (SELECT production_place FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE production_place  <> '' AND  production_place IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 )), 
orig_prod_temp_sort = COALESCE(inscriptions.origin_sort, (SELECT production_place_sort FROM objects INNER JOIN objects_inscriptions_xref ON objects.objects_id = objects_inscriptions_xref.objects_id WHERE production_place_sort IS NOT NULL and objects_inscriptions_xref.inscriptions_id = NEW.inscriptions_id LIMIT 1 ))
 WHERE inscriptions.inscriptions_id = NEW.inscriptions_id; 
UPDATE inscriptions SET region_temp = COALESCE(inscriptions.orig_prod_temp, inscriptions.inst_prov_temp),
region_temp_sort = COALESCE(inscriptions.orig_prod_temp_sort, inscriptions.inst_prov_temp_sort)
 WHERE inscriptions.inscriptions_id = NEW.inscriptions_id;  
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.personal_names_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `personal_names_BEFORE_INSERT` BEFORE INSERT ON `personal_names` FOR EACH ROW BEGIN
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
	SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
	SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);


SET NEW.ranke_sort = LEFT(natural_sort_format(NEW.ranke,7, ""),190);
IF  IFNULL(  NEW.personal_names_id, 0) = 0 THEN 
	SET NEW.personal_names_id = make_id(table_id_from_name("personal_names"),(SELECT MAX(record_id_from_id(personal_names_id)) + 1 FROM personal_names));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.personal_names_BEFORE_UPDATE
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `personal_names_BEFORE_UPDATE` BEFORE UPDATE ON `personal_names` FOR EACH ROW BEGIN
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
	SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
	SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);

SET NEW.ranke_sort = LEFT(natural_sort_format(NEW.ranke,7, ""),190);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.persons_attestations_xref_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `persons_attestations_xref_BEFORE_INSERT` BEFORE INSERT ON `persons_attestations_xref` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.persons_attestations_xref_id, 0) = 0 THEN 
	SET NEW.persons_attestations_xref_id = make_id(table_id_from_name("persons_attestations_xref"),(SELECT MAX(record_id_from_id(persons_attestations_xref_id)) + 1 FROM persons_attestations_xref));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.persons_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `persons_BEFORE_INSERT` BEFORE INSERT ON `persons` FOR EACH ROW BEGIN
SET NEW.title_string_sort = sort_transl(NEW.title_string);
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.title_string_search = search_transl(NEW.title_string);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
SET NEW.dating_sort_start = (SELECT sort_date_range_start from thesauri where item_name = NEW.dating);
SET NEW.dating_sort_end = (SELECT sort_date_range_end from thesauri where item_name = NEW.dating);
	SET NEW.region_sort = (SELECT latitude from places where place_name = NEW.region);
IF  IFNULL(  NEW.persons_id, 0) = 0 THEN 
	SET NEW.persons_id = make_id(table_id_from_name("persons"),(SELECT MAX(record_id_from_id(persons_id)) + 1 FROM persons));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.persons_BEFORE_UPDATE
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `persons_BEFORE_UPDATE` BEFORE UPDATE ON `persons` FOR EACH ROW BEGIN
SET NEW.title_string_sort = sort_transl(NEW.title_string);
SET NEW.personal_name_sort = sort_transl(NEW.personal_name);
SET NEW.title_string_search = search_transl(NEW.title_string);
SET NEW.personal_name_search = search_transl(NEW.personal_name);
SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
SET NEW.dating_sort_start = (SELECT sort_date_range_start from thesauri where item_name = NEW.dating);
SET NEW.dating_sort_end = (SELECT sort_date_range_end from thesauri where item_name = NEW.dating);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.persons_bonds_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `persons_bonds_BEFORE_INSERT` BEFORE INSERT ON `persons_bonds` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.persons_bonds_id, 0) = 0 THEN 
	SET NEW.persons_bonds_id = make_id(table_id_from_name("persons_bonds"),(SELECT MAX(record_id_from_id(persons_bonds_id)) + 1 FROM persons_bonds));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.places_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `places_BEFORE_INSERT` BEFORE INSERT ON `places` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.places_id, 0) = 0 THEN 
	SET NEW.places_id = make_id(table_id_from_name("places"),(SELECT MAX(record_id_from_id(places_id)) + 1 FROM places));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.publications_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `publications_BEFORE_INSERT` BEFORE INSERT ON `publications` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.publications_id, 0) = 0 THEN 
	SET NEW.publications_id = make_id(table_id_from_name("publications"),(SELECT MAX(record_id_from_id(publications_id)) + 1 FROM publications));
END IF;
	SET NEW.author_year_sort  = invert_author_year(NEW.author_year);
	SET NEW.year  = CAST(REGEXP_SUBSTR(NEW.author_year, "\d+") AS SIGNED);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.publications_before_update
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `publications_before_update` BEFORE UPDATE ON `publications` FOR EACH ROW BEGIN
	SET NEW.author_year_sort  = invert_author_year(NEW.author_year);
	SET NEW.year  = CAST(REGEXP_SUBSTR(NEW.author_year, "\d+") AS SIGNED);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.spellings_attestations_xref_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `spellings_attestations_xref_BEFORE_INSERT` BEFORE INSERT ON `spellings_attestations_xref` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.spellings_attestations_xref_id, 0) = 0 THEN 
	SET NEW.spellings_attestations_xref_id = make_id(table_id_from_name("spellings_attestations_xref"),(SELECT MAX(record_id_from_id(spellings_attestations_xref_id)) + 1 FROM spellings_attestations_xref));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.spellings_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `spellings_BEFORE_INSERT` BEFORE INSERT ON `spellings` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.spellings_id, 0) = 0 THEN 
	SET NEW.spellings_id = make_id(table_id_from_name("spellings"),(SELECT MAX(record_id_from_id(spellings_id)) + 1 FROM spellings));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.thesauri_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `thesauri_BEFORE_INSERT` BEFORE INSERT ON `thesauri` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.thesauri_id, 0) = 0 THEN 
	SET NEW.thesauri_id = make_id(table_id_from_name("thesauri"),(SELECT MAX(record_id_from_id(thesauri_id)) + 1 FROM thesauri));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.titles_att_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `titles_att_BEFORE_INSERT` BEFORE INSERT ON `titles_att` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.titles_att_id, 0) = 0 THEN 
	SET NEW.titles_att_id = make_id(table_id_from_name("titles_att"),(SELECT MAX(record_id_from_id(titles_att_id)) + 1 FROM titles_att));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.titles_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `titles_before_insert` BEFORE INSERT ON `titles` FOR EACH ROW BEGIN
SET NEW.title_sort = sort_transl(NEW.title);
SET NEW.title_search = search_transl(NEW.title);
SET NEW.ward_fischer_sort = LEFT(natural_sort_format(NEW.ward_fischer,7, ""),190);
SET NEW.hannig_sort = LEFT(natural_sort_format(NEW.hannig,7, ""),190);
SET NEW.taylor_sort = LEFT(natural_sort_format(NEW.taylor,7, ""),190);
SET NEW.ayedi_sort = LEFT(natural_sort_format(NEW.ayedi,7, ""),190);
	SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
	SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);

IF  IFNULL(  NEW.titles_id, 0) = 0 THEN 
	SET NEW.titles_id = make_id(table_id_from_name("titles"),(SELECT MAX(record_id_from_id(titles_id)) + 1 FROM titles));
END IF;
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.titles_BEFORE_UPDATE
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ZERO_IN_DATE,NO_ZERO_DATE,NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `titles_BEFORE_UPDATE` BEFORE UPDATE ON `titles` FOR EACH ROW BEGIN
SET NEW.title_sort = sort_transl(NEW.title);
SET NEW.title_search = search_transl(NEW.title);
SET NEW.ward_fischer_sort = LEFT(natural_sort_format(NEW.ward_fischer,7, ""),190);
SET NEW.hannig_sort = LEFT(natural_sort_format(NEW.hannig,7, ""),190);
SET NEW.taylor_sort = LEFT(natural_sort_format(NEW.taylor,7, ""),190);
SET NEW.ayedi_sort = LEFT(natural_sort_format(NEW.ayedi,7, ""),190);
SET NEW.usage_area_sort = (SELECT latitude from places where place_name = NEW.usage_area);
SET NEW.usage_period_sort = (SELECT sort_date_range_start+sort_date_range_end from thesauri where item_name = NEW.usage_period);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.title_relations_before_insert
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `title_relations_before_insert` BEFORE INSERT ON `title_relations` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.title_relations_id, 0) = 0 THEN 
	SET NEW.title_relations_id = make_id(table_id_from_name("title_relations"),(SELECT MAX(record_id_from_id(title_relations_id)) + 1 FROM title_relations));
END IF;


END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

-- Dumping structure for trigger www10000ver6.workshops_BEFORE_INSERT
SET @OLDTMP_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_ENGINE_SUBSTITUTION';
DELIMITER //
CREATE TRIGGER `workshops_BEFORE_INSERT` BEFORE INSERT ON `workshops` FOR EACH ROW BEGIN
IF  IFNULL(  NEW.workshops_id, 0) = 0 THEN 
	SET NEW.workshops_id = make_id(table_id_from_name("workshops"),(SELECT MAX(record_id_from_id(workshops_id)) + 1 FROM workshops));
END IF;
SET NEW.title_sort = natural_sort_format(NEW.title,7, "");
SET NEW.production_place_sort = (SELECT latitude from places where place_name = NEW.production_place);
SET NEW.dating_sort_start = (SELECT sort_date_range_start from thesauri where item_name = NEW.dating);
SET NEW.dating_sort_end = (SELECT sort_date_range_end from thesauri where item_name = NEW.dating);
END//
DELIMITER ;
SET SQL_MODE=@OLDTMP_SQL_MODE;

/*!40103 SET TIME_ZONE=IFNULL(@OLD_TIME_ZONE, 'system') */;
/*!40101 SET SQL_MODE=IFNULL(@OLD_SQL_MODE, '') */;
/*!40014 SET FOREIGN_KEY_CHECKS=IFNULL(@OLD_FOREIGN_KEY_CHECKS, 1) */;
/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40111 SET SQL_NOTES=IFNULL(@OLD_SQL_NOTES, 1) */;
