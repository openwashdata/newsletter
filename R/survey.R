# survey.R: fetch the answers to a Buttondown survey as counts
#
# Run once per issue, from the root of the repository:
#
#   Rscript R/survey.R monitoringgap "2026-10-20 07:00"
#
# The first argument is the survey code, the second the time the issue
# with the survey was sent (UTC, as Buttondown stores it). The script
# writes data/survey-<code>.csv with one row per answer option.
#
# Only counts leave this script: no addresses, no comments and no
# times. The API key is read from the macOS keychain (service
# "buttondown") and is never written to a file.
#
# Two columns of counts:
#
#   n_all   every answer that Buttondown recorded after the send
#   n       the answers that count as given by a reader
#
# An answer does not count as given by a reader when it was recorded
# in the first 20 minutes after the send. Mail servers open the links
# of an incoming email to scan them, and the first answer of a survey
# is such a link. For issue 24 this gave 29 answers for the first
# option within 16 minutes of the send, and none for the other
# options in that time. Answers recorded before the send are test
# answers and are left out of both columns.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) {
  stop("Usage: Rscript R/survey.R <survey code> \"<send time, UTC>\"",
    call. = FALSE)
}
code <- args[[1]]
sent <- as.POSIXct(args[[2]], tz = "UTC")
scan_window <- 20 * 60

key <- system2("security",
  c("find-generic-password", "-s", "buttondown", "-w"), stdout = TRUE)

fetch <- function(path) {
  url <- paste0("https://api.buttondown.com/v1/", path)
  results <- list()
  while (!is.null(url)) {
    page <- httr2::request(url) |>
      httr2::req_headers(Authorization = paste("Token", key)) |>
      httr2::req_perform() |>
      httr2::resp_body_json()
    results <- c(results, page$results)
    url <- page$`next`
  }
  results
}

survey <- Filter(function(s) identical(s$identifier, code),
  fetch("surveys"))
if (length(survey) != 1) {
  stop("No survey with the code '", code, "'.", call. = FALSE)
}
survey <- survey[[1]]
options <- unlist(survey$answers)

given <- Filter(function(a) identical(a$survey_id, survey$id),
  fetch("survey_responses"))
position <- match(vapply(given, function(a) a$answer, character(1)),
  options)
time <- as.POSIXct(
  substr(vapply(given, function(a) a$creation_date, character(1)), 1, 19),
  format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")

after_send <- time >= sent
by_reader <- time >= sent + scan_window

counts <- data.frame(
  question = survey$question,
  answer = options,
  n_all = tabulate(position[after_send], nbins = length(options)),
  n = tabulate(position[by_reader], nbins = length(options))
)

if (!dir.exists("data")) dir.create("data")
target <- file.path("data", paste0("survey-", code, ".csv"))
utils::write.csv(counts, target, row.names = FALSE, fileEncoding = "UTF-8")
cat("written:", target, "|", sum(counts$n_all), "answers after the send,",
  sum(counts$n), "count as given by a reader\n")
