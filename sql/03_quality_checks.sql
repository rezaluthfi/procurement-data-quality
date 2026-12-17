\encoding UTF8

DROP VIEW  IF EXISTS core.v_goods_clean;
DROP TABLE IF EXISTS core.dq_summary;
DROP TABLE IF EXISTS core.line_flags;

CREATE TABLE core.line_flags AS
WITH dup AS (
    SELECT row_no,
           row_number() OVER (
               PARTITION BY creation_date, purchase_date, fiscal_year, lpa_number, purchase_order_number,
                            requisition_number, acquisition_type, sub_acquisition_type, acquisition_method,
                            sub_acquisition_method, department_name, supplier_code, supplier_name,
                            supplier_qualifications, supplier_zip_code, calcard, btrim(item_name, E' \t\r\n'),
                            btrim(item_description, E' \t\r\n'), quantity, btrim(unit_price), btrim(total_price),
                            classification_codes, normalized_unspsc
               ORDER BY row_no) AS copy_no
    FROM raw.purchase_order
),
price_ref AS (
    -- qty 1 is mostly lump-sum orders, unit price = contract value
    SELECT lower(item_name) AS item, unspsc,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY unit_price) AS median_price,
           count(*) AS n
    FROM core.fact_po_line
    WHERE acquisition_type IN ('NON-IT Goods', 'IT Goods') AND quantity > 1 AND unit_price > 0
    GROUP BY 1, 2
    HAVING count(*) >= 10
),
multi_code AS (
    SELECT supplier_group
    FROM core.dim_supplier
    WHERE supplier_group <> 'UNKNOWN'
    GROUP BY 1 HAVING count(*) > 1
),
po_dept AS (
    SELECT po_number FROM core.fact_po_line
    GROUP BY 1 HAVING count(DISTINCT department_id) > 1
),
po_supplier AS (
    SELECT department_id, po_number FROM core.fact_po_line
    GROUP BY 1, 2 HAVING count(DISTINCT supplier_code) > 1
)
SELECT f.row_no,
       f.total_price,
       p.median_price,
       dup.copy_no > 1                                                         AS duplicate_row,
       f.total_price IS NULL                                                   AS missing_amount,
       f.purchase_date IS NULL                                                 AS missing_purchase_date,
       COALESCE(f.purchase_date < DATE '1980-01-01'
             OR f.purchase_date > f.creation_date + INTERVAL '1 year', false)  AS impossible_purchase_date,
       COALESCE(f.purchase_date > f.creation_date
            AND f.purchase_date <= f.creation_date + INTERVAL '1 year', false) AS po_dated_after_entry,
       COALESCE(abs(f.quantity * f.unit_price - f.total_price) > 1
            AND abs(f.quantity * f.unit_price - f.total_price)
                > 0.01 * abs(f.total_price), false)                            AS total_mismatch,
       COALESCE(f.total_price < 0, false)                                      AS negative_amount,
       COALESCE(f.total_price = 0, false)                                      AS zero_amount,
       f.unspsc IS NULL                                                        AS missing_category,
       COALESCE(f.unspsc IS NOT NULL AND c.segment_code IS NULL, false)        AS category_not_in_reference,
       COALESCE(f.acquisition_type IN ('NON-IT Goods', 'IT Goods')
            AND left(c.segment_code, 2)::int BETWEEN 70 AND 94, false)         AS goods_with_service_code,
       (f.supplier_code IS NULL OR s.supplier_group = 'UNKNOWN')               AS unknown_supplier,
       m.supplier_group IS NOT NULL                                            AS supplier_multi_code,
       pd.po_number IS NOT NULL                                                AS po_number_multi_dept,
       ps.po_number IS NOT NULL                                                AS po_multi_supplier,
       COALESCE(f.unit_price >= 10 * p.median_price, false)                    AS price_outlier
FROM core.fact_po_line f
JOIN dup USING (row_no)
LEFT JOIN core.dim_commodity c ON c.unspsc = f.unspsc
LEFT JOIN core.dim_supplier  s ON s.supplier_code = f.supplier_code
LEFT JOIN multi_code m ON m.supplier_group = s.supplier_group
LEFT JOIN po_dept pd ON pd.po_number = f.po_number
LEFT JOIN po_supplier ps ON ps.department_id = f.department_id AND ps.po_number = f.po_number
LEFT JOIN price_ref p ON p.item = lower(f.item_name) AND p.unspsc = f.unspsc
                     AND f.quantity > 1 AND f.unit_price > 0
                     AND f.acquisition_type IN ('NON-IT Goods', 'IT Goods');

ALTER TABLE core.line_flags ADD PRIMARY KEY (row_no);

CREATE TABLE core.dq_summary AS
SELECT v.no, v.cek, count(*) AS baris,
       round(100.0 * count(*) / (SELECT count(*) FROM core.line_flags), 2) AS persen_baris,
       round(sum(l.total_price)) AS nilai_usd,
       v.perlakuan
FROM core.line_flags l
CROSS JOIN LATERAL (VALUES
    ( 1, 'Exact duplicate line',                    duplicate_row,             'Exclude, confirm with data owner'),
    ( 2, 'Missing quantity and amount',             missing_amount,            'Exclude'),
    ( 3, 'Missing purchase date',                   missing_purchase_date,     'Use creation date'),
    ( 4, 'Implausible purchase date',               impossible_purchase_date,  'Use creation date'),
    ( 5, 'Purchase date after entry date',          po_dated_after_entry,      'Use creation date'),
    ( 6, 'Total differs from quantity x price',     total_mismatch,            'Use recorded total'),
    ( 7, 'Negative amount',                         negative_amount,           'Keep as reduction or correction'),
    ( 8, 'Zero amount',                             zero_amount,               'Keep, exclude from price averages'),
    ( 9, 'Missing category',                        missing_category,          'Report as Uncategorized'),
    (10, 'Supplier name with several codes',        supplier_multi_code,       'Review merge candidates'),
    (11, 'Unknown or missing supplier',             unknown_supplier,          'Exclude from supplier ranking'),
    (12, 'Category code not in reference',          category_not_in_reference, 'Report as Uncategorized'),
    (13, 'Goods with a service category code',      goods_with_service_code,   'Exclude from goods analysis'),
    (14, 'PO number used by several departments',   po_number_multi_dept,      'Use department + PO number as key'),
    (15, 'PO with several suppliers',               po_multi_supplier,         'Review manually'),
    (16, 'Unit price at least 10x the median',      price_outlier,             'Review, unit of measure may differ')
) AS v(no, cek, kena, perlakuan)
WHERE v.kena
GROUP BY v.no, v.cek, v.perlakuan
ORDER BY v.no;

-- goods only
CREATE VIEW core.v_goods_clean AS
SELECT f.row_no, d.department_name, f.department_id, f.po_number,
       f.supplier_code, s.supplier_name, COALESCE(s.supplier_group, 'UNKNOWN') AS supplier_group,
       f.creation_date, f.fiscal_year, f.acquisition_type, f.acquisition_method,
       COALESCE(c.segment_title, 'Uncategorized') AS segment_title,
       COALESCE(c.family_title,  'Uncategorized') AS family_title,
       f.item_name, f.quantity, f.unit_price, f.total_price,
       l.price_outlier, l.unknown_supplier, l.supplier_multi_code
FROM core.fact_po_line f
JOIN core.line_flags l USING (row_no)
JOIN core.dim_department d USING (department_id)
LEFT JOIN core.dim_supplier  s ON s.supplier_code = f.supplier_code
LEFT JOIN core.dim_commodity c ON c.unspsc = f.unspsc
WHERE f.acquisition_type IN ('NON-IT Goods', 'IT Goods')
  AND NOT l.duplicate_row
  AND NOT l.missing_amount
  AND NOT l.goods_with_service_code;

\echo 'Data quality summary'
SELECT * FROM core.dq_summary ORDER BY no;

\echo 'Goods in scope'
SELECT count(*) AS lines, count(DISTINCT (department_id, po_number)) AS po_count,
       round(sum(total_price)) AS spend_usd
FROM core.v_goods_clean;

\echo 'Spend by acquisition type'
SELECT acquisition_type, count(*) AS lines, round(sum(total_price)) AS value_usd,
       round(100 * sum(total_price) / sum(sum(total_price)) OVER (), 1) AS pct_value
FROM core.fact_po_line GROUP BY 1 ORDER BY 3 DESC;

\echo 'Suppliers with several codes, top 15'
SELECT supplier_group, count(DISTINCT supplier_code) AS code_count,
       string_agg(DISTINCT supplier_name, ' | ') AS name_variants,
       round(sum(total_price)) AS spend_usd
FROM core.v_goods_clean
WHERE supplier_multi_code
GROUP BY 1 HAVING count(DISTINCT supplier_code) > 1
ORDER BY spend_usd DESC LIMIT 15;

\echo 'Unit price outliers, top 15'
SELECT v.department_name, v.po_number, v.supplier_name, v.item_name, v.quantity, v.unit_price,
       round(l.median_price::numeric, 2) AS median, round(v.unit_price / l.median_price::numeric) AS times_median,
       v.total_price
FROM core.v_goods_clean v JOIN core.line_flags l USING (row_no)
WHERE v.price_outlier
ORDER BY v.total_price DESC LIMIT 15;

\copy (SELECT no, cek AS "check", baris AS lines, persen_baris AS percent_of_lines, nilai_usd AS value_usd, perlakuan AS treatment FROM core.dq_summary ORDER BY no) TO 'output/dq_summary.csv' WITH (FORMAT csv, HEADER true)
