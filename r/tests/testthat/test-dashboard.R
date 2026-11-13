t0 <- as.POSIXct("2026-03-01 10:00:00", tz = "UTC")
at <- function(min) t0 + min * 60

test_that("clinical cohorts follow the SEMSTAR zones", {
  expect_equal(classify_cohort(60, 100, FALSE), COHORTS[["hcc"]])          # SBP under 70
  expect_equal(classify_cohort(85, 120, FALSE), COHORTS[["hcc"]])          # SBP under 90 with HR over 108
  expect_equal(classify_cohort(85, NA, FALSE), COHORTS[["hcc"]])           # severe hypotension, heart rate missing
  expect_equal(classify_cohort(120, 80, TRUE), COHORTS[["hcc"]])           # cardiac arrest
  expect_equal(classify_cohort(100, 110, FALSE), COHORTS[["at_risk"]])     # Shock Index 1.1
  expect_equal(classify_cohort(120, 90, FALSE), COHORTS[["low_risk"]])     # Shock Index 0.75
  expect_equal(classify_cohort(NA, 90, FALSE), COHORTS[["unknown"]])
  expect_equal(classify_cohort(c(60, 120), c(100, 90), c(FALSE, FALSE)), c(COHORTS[["hcc"]], COHORTS[["low_risk"]]))
})

test_that("etiology and injury groups", {
  expect_equal(decode_injury_cause(c("V43.5", "W01", "X95", "Y04", "W31.9", "X78", "", NA, "T71")),
    c("Transport Accident (MVC/MCC)", "Fall", "Assault / Violence", "Assault / Violence", "Contact / Mechanical Force", "Self-Harm",
      "Not Specified", "Not Specified", "Other Trauma / Injury"))
  expect_equal(classify_etiology("mvc", "Not Specified", NA), "Trauma")              # the recorded cause of bleeding decides
  expect_equal(classify_etiology("gi_bleed", "Fall", "S09.90"), "Medical")
  expect_equal(classify_etiology(NA, "Fall", NA), "Trauma")                          # otherwise the cause of injury
  expect_equal(classify_etiology(NA, "Not Specified", "S27.0"), "Trauma")            # or a traumatic impression code
  expect_equal(classify_etiology(NA, "Not Specified", "K92.2"), "Medical")
})

test_that("the per-patient table has the timings, vitals, products and place of each transfused patient", {
  responses <- data.frame(id = c("a", "b", "c"), agency_id = "x", agency_name = "X", age = c(40, 70, 30), sex = c("Male", "Female", "Male"),
    race = c("White", NA, "Asian"), bleeding_cause = c("MVC victim", "GI bleed", "Fall"), bleeding_cause_code = c("mvc", "gi_bleed", "fall"),
    impression = c("Injury", "GI bleed", "Injury"), impression_code = c("T14.90", "K92.2", "T14.90"), injury_code = c("V43.5", NA, "W01"),
    incident_zip = c("30161", "99999", "30161"), incident_city = c("Rome", "", "Rome"), incident_county = c("Floyd", "", "Floyd"),
    pcr_count = c(2L, 1L, 1L), agencies = c("X, Y", "X", "X"), stringsAsFactors = FALSE)
  responses$psap_call_at <- c(at(-3), as.POSIXct(NA, tz = "UTC"), at(0))
  responses$unit_notified_at <- c(at(0), at(0), at(0))
  responses$arrived_scene_at <- c(at(10), at(8), at(5))
  responses$left_scene_at <- c(at(30), at(20), at(15))
  responses$arrived_destination_at <- c(at(60), at(50), at(40))
  transfusions <- data.frame(response_id = c("a", "a", "a", "b"), product_code = c("33389009", "71493000", "116861002", "180208003"),
    product = c("Whole blood", "Packed red blood cells (RBC)", "Plasma", "Platelets"), stringsAsFactors = FALSE)
  transfusions$started_at <- c(at(20), at(28), at(30), at(400))
  transfusions$stopped_at <- transfusions$started_at + 600
  vitals <- data.frame(response_id = c("a", "a", "a", "a"), sbp = c(80, 76, 100, 110), dbp = c(50, 46, 60, 70), heart_rate = c(120, 126, 105, 95),
    spo2 = c(92, 91, 96, 98), resp_rate = c(24, 26, 20, 18), avpu = c("Alert", "Verbal", "Alert", "Alert"), stringsAsFactors = FALSE)
  vitals$taken_at <- c(at(12), at(18), at(35), at(58))
  d <- list(responses = responses, transfusions = transfusions, vitals = vitals,
    medications = data.frame(response_id = c("a", "a"), medication = c("Tranexamic Acid (TXA)", "Calcium Chloride"), stringsAsFactors = FALSE),
    procedures = data.frame(response_id = character(0)), arrests = data.frame(response_id = "b", cardiac_arrest = "Yes, Prior to Any EMS Arrival", stringsAsFactors = FALSE),
    encounters = data.frame(id = character(0), response_id = character(0)), reactions = data.frame(encounter_id = character(0)))
  centroids <- data.frame(zip = "30161", lat = 34.24, lon = -85.17, stringsAsFactors = FALSE)
  df <- case_table(d, centroids = centroids)

  expect_equal(df$PatientID, c("P-A", "P-B"))                       # the untransfused patient is not in the table
  # Every chart of the dashboard can be drawn for the report from the same table.
  expect_setequal(names(REPORT_SECTIONS), c("executive", "clinical", "demographics", "map", "outcomes"))
  drawn <- 0
  for (section in names(REPORT_SECTIONS)) {
    for (item in suppressWarnings(report_charts(section, df, d))) {   # the tooltip text of the dashboard is ignored in print
      if (is.null(item$plot)) next
      expect_s3_class(item$plot, "ggplot")
      expect_error(suppressWarnings(ggplot2::ggplot_build(item$plot)), NA)
      drawn <- drawn + 1
    }
  }
  expect_gte(drawn, 18)                                             # 6 executive, 4 clinical, 9 demographics, the map; no follow-up here
  expect_equal(length(report_charts("executive", df[0, ], d)), 0)   # nothing to draw without patients
  zips <- scene_zip_summary(df)
  expect_equal(zips$SceneZIP, "30161"); expect_equal(zips$Count, sum(df$SceneZIP == "30161"))
  expect_equal(names(scene_zip_table(df))[1:4], c("Scene ZIP", "City", "County", "Patients"))
  # The patient label is the registry number; a record without one gets a short code.
  expect_equal(patient_label(data.frame(id = c("a", "b", "c"), registry_number = c("TFR-2026-000042", NA, ""), stringsAsFactors = FALSE)),
               c("TFR-2026-000042", "P-B", "P-C"))
  expect_equal(patient_label(data.frame(id = character(0))), character(0))
  d2 <- d; d2$responses$registry_number <- c("TFR-2026-000001", "TFR-2026-000002", "TFR-2026-000003")[seq_len(nrow(d2$responses))]
  expect_equal(case_table(d2, centroids = centroids)$PatientID, c("TFR-2026-000001", "TFR-2026-000002"))
  a <- df[1, ]
  expect_equal(a$TimeToBlood, 10)                                   # scene arrival to first blood
  expect_equal(a$TimePSAPToBlood, 23)                               # 911 call to first blood
  expect_equal(c(a$WB_Count, a$PRBC_Count, a$Plasma_Count, a$Platelet_Count), c(1, 1, 1, 0))
  expect_equal(a$WBEU, 2)                                           # 1 whole blood + (1 PRBC + 1 plasma) / 2
  expect_equal(c(a$SBP, a$HR, a$AVPU), c("76", "126", "Verbal"))    # the set just before blood, not the first set
  expect_equal(a$MAP, round((76 + 2 * 46) / 3, 1))
  expect_equal(c(a$SBP_Post, a$HR_Post), c(110, 95))                # the last set after blood
  expect_equal(a$ShockIndex, round(126 / 76, 2))
  expect_equal(a$DeltaSI, round(95 / 110, 2) - round(126 / 76, 2))
  expect_true(a$TXA_Given && a$Calcium_Given && a$TXA_Eligible)
  expect_equal(c(a$Etiology, a$InjuryCause, a$Cohort), c("Trauma", "Transport Accident (MVC/MCC)", COHORTS[["hcc"]]))
  expect_equal(c(a$Lat, a$Lon, a$PCRs), c(34.24, -85.17, 2))
  b <- df[2, ]
  expect_true(is.na(b$TimeToBlood) && is.na(b$TimePSAPToBlood))     # over the plausible limits: treated as a data error
  expect_true(b$CardiacArrest)
  expect_equal(c(b$Etiology, b$Cohort, b$Race), c("Medical", COHORTS[["hcc"]], "Unknown/Not Recorded"))
  expect_true(is.na(b$Lat))                                         # unknown ZIP: no place on the map
  expect_equal(nrow(filter_cases(df, etiology = "Trauma")), 1)
  expect_equal(nrow(filter_cases(df, agency = "Y")), 1)             # a linked agency keeps the patient
  expect_equal(nrow(filter_cases(df, age = c(60, 100), gender = "Female")), 1)
})
