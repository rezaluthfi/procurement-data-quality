# Procurement Spend & Data Quality Analysis

Assessment of three years of public-sector purchase orders: how reliable the data is, where goods spend goes, and what a procurement team should fix first.

**Tools:** PostgreSQL, SQL, Power BI
**Data:** 344,504 purchase order lines, State of California, July 2012 to June 2015
**Type:** Independent portfolio project based on public data

![Spend Overview](images/spend-overview.png)

## Executive summary

After cleaning, goods spend totals **$4.08 billion** across **124,564 purchase orders**. Three issues affect how that spend is planned, negotiated and reported:

| # | Finding | Size | Business impact |
|---|---|---|---|
| 1 | Spend peaks in June, the last month of the fiscal year | 17.7% of goods spend, about twice an even monthly share | Less time to compare offers and negotiate |
| 2 | The same supplier is registered under several codes | $157 million recorded outside the supplier's main code, across 516 suppliers | Understated supplier totals, weaker negotiating position |
| 3 | Services are recorded as goods | $1.32 billion, 24.5% of reported goods spend | Misleading category and supplier rankings |

## Business questions

1. Can the purchase order data be trusted for spend reporting?
2. When, with whom and on what is goods spend concentrated?
3. Which data issues should be fixed first?

## Findings

### 1. Year-end spending peak

June has the highest recorded spend in all three fiscal years (16.6%, 16.2% and 20.0%). Compared with the average of the other months, June has 55% more purchase orders, and the median order value is also 55% higher. This is consistent with budgets being used before year end, although the data alone cannot confirm the cause.

### 2. Fragmented supplier records

Codes were grouped by standardized supplier name. The share of spend outside the main code reaches 53% for ICL Performance Products and 39% for US Foodservice. A report by supplier code would understate both relationships.

### 3. Services recorded as goods

22,704 lines are entered as goods but carry a service category code. The largest is a $226 million highway realignment contract. Left in place, that single line makes the Department of Transportation the largest goods supplier.

## Recommendations

| Priority | Action | Suggested owner | How to measure it |
|---|---|---|---|
| 1 | Block entries where the purchase type conflicts with the category code | Procurement systems | Share of goods spend with a service code |
| 2 | Review supplier match candidates and merge confirmed duplicates, starting with the highest spend | Supplier master data | Spend outside the main supplier code |
| 3 | Review remaining budgets from April and schedule large purchases earlier | Procurement and finance | June share of annual spend |

## Data quality assessment

Sixteen checks run on every line. Records are flagged, not deleted, so each exclusion can be traced and reviewed.

![Data Quality](images/data-quality.png)

| Issue | Lines | Treatment |
|---|---|---|
| Supplier name with more than one code | 107,962 | Kept, listed for review |
| Goods with a service category code | 23,069 | Excluded from goods analysis |
| Missing purchase date | 17,421 | Creation date used for trends |
| Unknown or missing supplier | 4,509 | Kept in totals, excluded from supplier ranking |
| Suspected duplicate lines | 2,088 | Excluded from goods analysis |

Full results: [`output/dq_summary.csv`](output/dq_summary.csv). Counts cover all 344,504 lines, and one line can fail several checks. Finding 3 shows fewer lines because suspected duplicates are removed first.

## Approach

1. **Load** the source file unchanged into a `raw` schema.
2. **Model** the data as a star schema in `core`, with typed dates and amounts.
3. **Check** every line against 16 rules and store the flags.
4. **Analyze** goods purchases through the view `core.v_goods_clean` (240,184 lines).
5. **Report** in a two-page Power BI dashboard.

```mermaid
erDiagram
    dim_department ||--o{ fact_po_line : places
    dim_supplier |o--o{ fact_po_line : supplies
    dim_commodity |o--o{ fact_po_line : classifies
    fact_po_line ||--|| line_flags : "checked by"
```

Services are out of scope. They make up about 96% of total value, mostly large healthcare contracts, and would hide the pattern of goods purchases.

## Assumptions and limitations

- **Dates:** trends use the date an order was recorded, because the purchase date is often missing or mistyped. By purchase date, June accounts for 16.1% of spend, and the 2013-2014 peak moves to May.
- **Supplier matching** is based on name spelling only. Candidates have not been confirmed, and abbreviations or branches may be missed.
- **Purchase order count:** the dashboard shows 124,553 and SQL shows 124,564, because Power BI ignores upper and lower case when it compares PO numbers.
- **Duplicates** are suspected, not confirmed, because the source has no line number.
- **Unit prices** cannot be fully compared, because the source has no unit of measure.

## Repository structure

| Path | Content |
|---|---|
| `sql/01_schema.sql` | Tables and helper functions |
| `sql/02_load.sql` | Load, type conversion, star schema |
| `sql/03_quality_checks.sql` | 16 checks, line flags, clean view |
| `sql/04_findings.sql` | Queries behind the three findings |
| `output/dq_summary.csv` | Data quality results |
| `procurement-dashboard.pbix` | Power BI dashboard |

## How to reproduce

1. Download the CSV from [California Department of General Services](https://catalog.data.gov/dataset/purchase-order-data) and save it as `data/purchase_orders.csv`. It is not in this repository because it exceeds GitHub's file size limit.
2. In `psql`, run:

```
CREATE DATABASE procurement;
\c procurement
\cd 'C:/path/to/procurement-data-quality'
\i sql/01_schema.sql
\i sql/02_load.sql
\i sql/03_quality_checks.sql
\i sql/04_findings.sql
```

3. Check that `02_load.sql` reports 344,504 rows in both `raw` and `core`.
4. Open `procurement-dashboard.pbix` in Power BI Desktop and refresh, using your own server address and password.

## Author

Reza Luthfi Akbar, [rezaluthfi.space](https://rezaluthfi.space)
