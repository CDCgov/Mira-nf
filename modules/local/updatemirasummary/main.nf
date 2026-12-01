process UPDATEMIRASUMMARY {

    label 'process_single'
    label 'mira_oxide'

    input:
    path summary_csv
    path summary_html
    val nextclade_metadata
    path nextclade_tsv_files
    val virus
    val runid
    path nextclade_version_file

    output:
    path ('*.csv'), emit: summary_csv

    path ("mira_${runid}_summary.html"), emit: summary_html
    path ('*.json'), emit: summary_json
    path '*.parq', emit: summary_parq, optional: true
    path "versions.yml", emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def parquet_args = params.parquet_files ? '--parq' : ''

    """
    # Read Nextclade version from file
    nextclade_version=\$(cat ${nextclade_version_file})

    mkdir nextclade
    cp ${nextclade_tsv_files} ./nextclade

    mira-oxide summary-report-update \\
        --summary-csv ${summary_csv} \\
        --static-html-path ${summary_html} \\
        --nextclade_path ./nextclade \\
        --virus ${virus} \\
        --runid ${runid} \\
        --output-path ./ \\
        --nextclade-version \$nextclade_version \\
        --nextclade-metadata ${nextclade_metadata} \\
        ${parquet_args} \\
        ${args}

    cat mira_summary_html > mira_${runid}_summary.html

    cat <<-END_VERSIONS > versions.yml
    "${task.process}": updatemirasummary: mira-oxide \$(mira-oxide --version |& sed '1!d; s/python3 //')
    END_VERSIONS
    """

    stub:
    def args = task.ext.args ?: ''

    """
    echo ${args}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}": updatemirasummary: mira-oxide \$(mira-oxide --version |& sed '1!d; s/python3 //')
    END_VERSIONS
    """
}
