-- ============================================================
-- Retail Customer Analytics - SQL (MySQL 8)
-- Dataset: UCI Online Retail II (2009-2011)
-- Source tables (imported from the two Excel sheets):
--   year_2009_2010, year_2010_2011
-- ============================================================

USE ecommercecustomeranalytics;

-- ------------------------------------------------------------
-- 1. Combine both years into one table (RetailCombined)
--    Note: source dates are stored as text in yyyy-dd-mm format
--    (day and month were swapped on import), so %Y-%d-%m is used.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS RetailCombined;

CREATE TABLE RetailCombined AS
SELECT Invoice, StockCode, Description, Quantity,
  CASE
    WHEN TRIM(InvoiceDate) REGEXP '^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}( [0-9]{1,2}:[0-9]{2}(:[0-9]{2}([.][0-9]+)?)?)?$'
      THEN STR_TO_DATE(TRIM(InvoiceDate), '%Y-%d-%m %H:%i:%s.%f')
    WHEN TRIM(InvoiceDate) REGEXP '^[0-9]{1,2}-[0-9]{1,2}-[0-9]{4}( [0-9]{1,2}:[0-9]{2}(:[0-9]{2}([.][0-9]+)?)?)?$'
      THEN STR_TO_DATE(TRIM(InvoiceDate), '%d-%m-%Y %H:%i:%s.%f')
    ELSE NULL
  END AS InvoiceDate,
  CASE WHEN TRIM(Price) REGEXP '^-?[0-9]+([.][0-9]+)?$'
       THEN CAST(TRIM(Price) AS DECIMAL(10,2)) ELSE NULL END AS Price,
  CustomerID AS Customer_ID, Country, '2009-2010' AS SourceSheet
FROM year_2009_2010
UNION ALL
SELECT Invoice, StockCode, Description, Quantity,
  CASE
    WHEN TRIM(InvoiceDate) REGEXP '^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}( [0-9]{1,2}:[0-9]{2}(:[0-9]{2}([.][0-9]+)?)?)?$'
      THEN STR_TO_DATE(TRIM(InvoiceDate), '%Y-%d-%m %H:%i:%s.%f')
    WHEN TRIM(InvoiceDate) REGEXP '^[0-9]{1,2}-[0-9]{1,2}-[0-9]{4}( [0-9]{1,2}:[0-9]{2}(:[0-9]{2}([.][0-9]+)?)?)?$'
      THEN STR_TO_DATE(TRIM(InvoiceDate), '%d-%m-%Y %H:%i:%s.%f')
    ELSE NULL
  END AS InvoiceDate,
  CASE WHEN TRIM(Price) REGEXP '^-?[0-9]+([.][0-9]+)?$'
       THEN CAST(TRIM(Price) AS DECIMAL(10,2)) ELSE NULL END AS Price,
  CustomerID AS Customer_ID, Country, '2010-2011' AS SourceSheet
FROM year_2010_2011;

-- Check: expected 1,067,371 rows
SELECT COUNT(*) AS total_rows FROM RetailCombined;

-- ------------------------------------------------------------
-- 2. Remove duplicate rows (RetailCleaned)
-- ------------------------------------------------------------
DROP TABLE IF EXISTS RetailCleaned;

CREATE TABLE RetailCleaned AS
WITH Deduped AS (
  SELECT *,
         ROW_NUMBER() OVER (
           PARTITION BY Invoice, StockCode, Description, Quantity,
                        InvoiceDate, Price, Customer_ID, Country
           ORDER BY Invoice
         ) AS RowNum
  FROM RetailCombined
)
SELECT Invoice, StockCode, Description, Quantity, InvoiceDate,
       Price, Customer_ID, Country, SourceSheet
FROM Deduped
WHERE RowNum = 1;

-- Check: expected 1,033,036 rows
SELECT COUNT(*) AS clean_rows FROM RetailCleaned;

-- ------------------------------------------------------------
-- 3. Cancellation analysis (invoices starting with 'C')
-- ------------------------------------------------------------

-- 3a. Number of cancelled invoices and their value
SELECT COUNT(DISTINCT Invoice) AS cancelled_invoices,
       ROUND(SUM(CAST(Quantity AS SIGNED) * Price), 2) AS cancelled_revenue
FROM RetailCleaned
WHERE Invoice LIKE 'C%';

-- 3b. Cancel rate vs gross revenue
SELECT
  ROUND(SUM(CASE WHEN Invoice NOT LIKE 'C%'
                 THEN CAST(Quantity AS SIGNED) * Price END), 2) AS gross_revenue,
  ROUND(-SUM(CASE WHEN Invoice LIKE 'C%'
                  THEN CAST(Quantity AS SIGNED) * Price END), 2) AS cancelled_revenue,
  ROUND(-SUM(CASE WHEN Invoice LIKE 'C%'
                  THEN CAST(Quantity AS SIGNED) * Price END)
        / SUM(CASE WHEN Invoice NOT LIKE 'C%'
                   THEN CAST(Quantity AS SIGNED) * Price END) * 100, 2) AS cancel_rate_pct
FROM RetailCleaned;

-- 3c. Top 10 cancelled products (service/charge codes excluded)
SELECT StockCode, Description,
       SUM(ABS(CAST(Quantity AS SIGNED))) AS units_cancelled,
       ROUND(-SUM(CAST(Quantity AS SIGNED) * Price), 2) AS cancelled_value
FROM RetailCleaned
WHERE Invoice LIKE 'C%'
  AND StockCode NOT IN ('M', 'D', 'POST', 'BANK CHARGES', 'AMAZONFEE')
GROUP BY StockCode, Description
ORDER BY cancelled_value DESC
LIMIT 10;

-- 3d. Finding: the two largest cancelled items (23843, 23166) are
--     single bulk orders reversed within minutes, i.e. one-off outliers.
SELECT Invoice, InvoiceDate, Quantity, Price
FROM RetailCleaned
WHERE StockCode IN ('23843', '23166')
ORDER BY InvoiceDate;
