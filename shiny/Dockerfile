# Dashboard and report image: R, Shiny and the tidyverse, plus the packages for interactive charts and tables
# and a LaTeX distribution (TinyTeX) for the PDF stakeholder reports.
FROM rocker/shiny-verse:4.4.2
RUN install2.r --error --skipinstalled plotly DT png
RUN wget -q -O /tmp/TinyTeX.tar.gz https://github.com/rstudio/tinytex-releases/releases/download/daily/TinyTeX.tar.gz \
 && tar -xzf /tmp/TinyTeX.tar.gz -C /opt && rm /tmp/TinyTeX.tar.gz \
 && ln -s /opt/.TinyTeX/bin/*/* /usr/local/bin/
