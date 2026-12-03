process PREPAREMIRAREPORTS {
    label 'process_medium'
    label 'mira_oxide'

    input:
    path dais_outputs
    path support_file_path
    path irma_dir
    path samplesheet
    path qc_path
    val  platform
    val  virus
    val  irma_config_type
    val  runid
    val qc_setting

    output:
    path('*'), emit: all_files
    path('mira_summary_csv', emit: summary_csv, optional: true)
    path('mira_summary_html', emit: summary_html, optional: true)
    path('*.parq', emit: parquet_files, optional: true)
    path('nextclade_*.fasta', emit: nextclade_fasta_files, optional: true)
    path('*minor_variants.csv', emit: minor_variants_csv, optional: true)
    path 'versions.yml', emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def tables_args = params.parquet_files ? '--tables csv,json,parq' : '--tables csv,json'
    def summary_csv_passing = params.nextclade ? 'cat mira_*_summary.csv > mira_summary_csv' : ''
    def summary_html_passing = params.nextclade ? 'cat mira_*_summary.html > mira_summary_html' : ''

    """
    mkdir -p irma_reports
    mv ${irma_dir} irma_reports/

    if [ ${virus} = "flu" ]; then
    mira-oxide di-stats \\
        -a ./irma_reports \\
        -r ${runid}
    fi

    mira-oxide prepare-mira-reports \\
        --workdir-path ${support_file_path} \\
        --samplesheet ${samplesheet} \\
        --irma-path ./irma_reports \\
        --platform ${platform} \\
        --virus ${virus} \\
        --qc-yaml ${qc_path} \\
        --irma-config ${irma_config_type} \\
        --qc-template "${qc_setting}" \\
        --runid ${runid} \\
        --output-path ./ \\
        --fasta \\
        --figures json \\
        --html-summary \\
        ${tables_args} \\
        ${args}

    ${summary_csv_passing}
    ${summary_html_passing}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}": preparemirareports: mira-oxide \$(mira-oxide --version |& sed '1!d; s/mira-oxide //')
    END_VERSIONS
    """

    stub:
    """
    cat <<-END_VERSIONS > versions.yml
    "${task.process}": preparemirareports: mira-oxide \$(mira-oxide --version |& sed '1!d; s/mira-oxide //')
    END_VERSIONS
    """
}
