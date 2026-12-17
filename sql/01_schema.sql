-- raw: source CSV as text, core: typed star schema

DROP SCHEMA IF EXISTS core CASCADE;
DROP SCHEMA IF EXISTS raw  CASCADE;
CREATE SCHEMA raw;
CREATE SCHEMA core;

CREATE TABLE raw.purchase_order (
    row_no                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    creation_date           text,
    purchase_date           text,
    fiscal_year             text,
    lpa_number              text,
    purchase_order_number   text,
    requisition_number      text,
    acquisition_type        text,
    sub_acquisition_type    text,
    acquisition_method      text,
    sub_acquisition_method  text,
    department_name         text,
    supplier_code           text,
    supplier_name           text,
    supplier_qualifications text,
    supplier_zip_code       text,
    calcard                 text,
    item_name               text,
    item_description        text,
    quantity                text,
    unit_price              text,
    total_price             text,
    classification_codes    text,
    normalized_unspsc       text,
    commodity_title         text,
    class_code              text,
    class_title             text,
    family_code             text,
    family_title            text,
    segment_code            text,
    segment_title           text,
    location                text,
    remove_amerisource      text
);

-- ($1,234.50) is negative
CREATE FUNCTION core.to_money(v text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN v LIKE '%(%' THEN -1 ELSE 1 END
           * NULLIF(regexp_replace(v, '[^0-9.]', '', 'g'), '')::numeric
$$;

CREATE FUNCTION core.normalize_supplier(v text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT COALESCE(NULLIF(btrim(regexp_replace(
             regexp_replace(
               regexp_replace(replace(upper(v), '&', ' AND '), '[^A-Z0-9 ]', '', 'g'),
               '\m(INC|INCORPORATED|LLC|LLP|LP|CORP|CORPORATION|CO|COMPANY|LTD|LIMITED|THE|DBA)\M', '', 'g'),
             '\s+', ' ', 'g')), ''),
           upper(btrim(v)))
$$;

CREATE TABLE core.dim_department (
    department_id   int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name text NOT NULL UNIQUE
);

CREATE TABLE core.dim_supplier (
    supplier_code  text PRIMARY KEY,
    supplier_name  text NOT NULL,
    supplier_group text
);

CREATE TABLE core.dim_commodity (
    unspsc          text PRIMARY KEY,
    commodity_title text,
    class_title     text,
    family_title    text,
    segment_code    text,
    segment_title   text
);

-- one row per PO line
CREATE TABLE core.fact_po_line (
    row_no             bigint PRIMARY KEY REFERENCES raw.purchase_order (row_no),
    department_id      int  NOT NULL REFERENCES core.dim_department,
    po_number          text NOT NULL,   -- not unique across departments
    supplier_code      text REFERENCES core.dim_supplier,
    unspsc             text REFERENCES core.dim_commodity,
    creation_date      date NOT NULL,
    purchase_date      date,
    fiscal_year        text NOT NULL,   -- Jul-Jun
    acquisition_type   text NOT NULL,
    acquisition_method text NOT NULL,
    is_calcard         boolean NOT NULL,
    item_name          text,
    item_description   text,
    quantity           numeric,
    unit_price         numeric,
    total_price        numeric
);
