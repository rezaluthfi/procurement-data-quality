\encoding UTF8

\echo '1a. June share by fiscal year, creation date'
SELECT fiscal_year,
       round(100 * sum(total_price) FILTER (WHERE extract(month FROM creation_date) = 6)
                 / sum(total_price), 1) AS june_pct
FROM core.v_goods_clean GROUP BY 1 ORDER BY 1;

\echo '1b. June share, creation date vs purchase date'
SELECT round(100 * sum(v.total_price) FILTER (WHERE extract(month FROM v.creation_date) = 6)
                 / sum(v.total_price), 1) AS by_creation_date,
       round(100 * sum(v.total_price) FILTER (WHERE extract(month FROM f.purchase_date) = 6
                                                AND f.purchase_date BETWEEN '2012-07-01' AND '2015-06-30')
                 / sum(v.total_price) FILTER (WHERE f.purchase_date BETWEEN '2012-07-01' AND '2015-06-30'), 1)
                                                           AS by_purchase_date
FROM core.v_goods_clean v JOIN core.fact_po_line f USING (row_no);

\echo '1c. June vs other months'
WITH po AS (
    SELECT department_id, po_number, min(creation_date) AS first_date, sum(total_price) AS value
    FROM core.v_goods_clean GROUP BY 1, 2
)
SELECT CASE WHEN extract(month FROM first_date) = 6 THEN 'June' ELSE 'Other months' END AS period,
       round(count(*)::numeric / count(DISTINCT date_trunc('month', first_date)))     AS avg_po_per_month,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY value)::numeric)      AS median_po_value
FROM po GROUP BY 1;

\echo '2. Spend outside the main supplier code'
WITH by_code AS (
    SELECT supplier_group, supplier_code, sum(total_price) AS spend
    FROM core.v_goods_clean WHERE supplier_multi_code
    GROUP BY 1, 2 HAVING sum(total_price) > 0
), by_supplier AS (
    SELECT supplier_group, count(*) AS code_count, sum(spend) AS total, max(spend) AS main_code
    FROM by_code GROUP BY 1 HAVING count(*) > 1
)
SELECT supplier_group, code_count, round(total) AS total_usd,
       round(total - main_code) AS outside_main_code_usd,
       round(100 * (1 - main_code / total)) AS outside_pct,
       count(*) OVER () AS supplier_count,
       round(sum(total - main_code) OVER ()) AS total_outside_usd
FROM by_supplier ORDER BY total - main_code DESC LIMIT 10;

\echo '3. Services recorded as goods'
SELECT count(*) FILTER (WHERE l.goods_with_service_code) AS lines,
       round(sum(f.total_price) FILTER (WHERE l.goods_with_service_code)) AS value_usd,
       round(100 * sum(f.total_price) FILTER (WHERE l.goods_with_service_code) / sum(f.total_price), 1) AS pct_of_goods
FROM core.fact_po_line f JOIN core.line_flags l USING (row_no)
WHERE f.acquisition_type IN ('NON-IT Goods', 'IT Goods') AND NOT l.duplicate_row;
