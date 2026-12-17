-- run from the project root

\encoding UTF8

\copy raw.purchase_order (creation_date, purchase_date, fiscal_year, lpa_number, purchase_order_number, requisition_number, acquisition_type, sub_acquisition_type, acquisition_method, sub_acquisition_method, department_name, supplier_code, supplier_name, supplier_qualifications, supplier_zip_code, calcard, item_name, item_description, quantity, unit_price, total_price, classification_codes, normalized_unspsc, commodity_title, class_code, class_title, family_code, family_title, segment_code, segment_title, location, remove_amerisource) FROM 'data/purchase_orders.csv' WITH (FORMAT csv, HEADER true)

INSERT INTO core.dim_department (department_name)
SELECT DISTINCT btrim(department_name) FROM raw.purchase_order ORDER BY 1;

INSERT INTO core.dim_supplier
SELECT DISTINCT btrim(supplier_code), btrim(supplier_name), core.normalize_supplier(supplier_name)
FROM raw.purchase_order
WHERE btrim(supplier_code) <> '';

INSERT INTO core.dim_commodity
SELECT btrim(normalized_unspsc),
       max(NULLIF(btrim(commodity_title), '')),
       max(NULLIF(btrim(class_title), '')),
       max(NULLIF(btrim(family_title), '')),
       max(NULLIF(btrim(segment_code), '')),
       max(NULLIF(btrim(segment_title), ''))
FROM raw.purchase_order
WHERE btrim(normalized_unspsc) <> ''
GROUP BY 1;

INSERT INTO core.fact_po_line
SELECT r.row_no,
       d.department_id,
       btrim(r.purchase_order_number),
       NULLIF(btrim(r.supplier_code), ''),
       NULLIF(btrim(r.normalized_unspsc), ''),
       to_date(r.creation_date, 'MM/DD/YYYY'),
       to_date(NULLIF(btrim(r.purchase_date), ''), 'MM/DD/YYYY'),
       r.fiscal_year,
       r.acquisition_type,
       r.acquisition_method,
       r.calcard = 'YES',
       NULLIF(btrim(r.item_name), ''),
       NULLIF(btrim(r.item_description), ''),
       NULLIF(btrim(r.quantity), '')::numeric,
       core.to_money(r.unit_price),
       core.to_money(r.total_price)
FROM raw.purchase_order r
JOIN core.dim_department d ON d.department_name = btrim(r.department_name);

CREATE INDEX ON core.fact_po_line (department_id, po_number);
CREATE INDEX ON core.fact_po_line (supplier_code);
CREATE INDEX ON core.fact_po_line (unspsc);
ANALYZE;

SELECT (SELECT count(*) FROM raw.purchase_order) AS raw_rows,
       (SELECT count(*) FROM core.fact_po_line)  AS core_rows,
       (SELECT sum(total_price) FROM core.fact_po_line) AS total_spend;
