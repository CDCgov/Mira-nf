process TRIMBARCODES {
    tag "${meta.id}:${barcode}"
    label 'process_medium'
    label 'irma_core'

    input:
    tuple val(meta), val(barcode), path(reads), val(seq)

    output:
    tuple val(meta), val(barcode), path('*_trimmed.fastq'), emit: bartrim_fastq
    tuple val(meta), val(barcode), path('*.pretrim_lengths.csv'), emit: pretrim_lengths
    tuple val(meta), val(barcode), path('*.posttrim_lengths.csv'), emit: posttrim_lengths
    tuple val(meta), val(barcode), path('*.bartrim.stdout.log'), emit: bartrim_log_out
    tuple val(meta), val(barcode), path('*.bartrim.stderr.log'), emit: bartrim_log_err
    path 'versions.yml', emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    // Keep the existing trimming behavior while allowing process.ext.args to override it.
    def args = task.ext.args ?: '--b-end b --b-hdist 3 --hard-trim 30 --verbose'
    def sample = meta.id
    def pretrim_lengths = "${sample}.${barcode}.pretrim_lengths.csv"
    def posttrim_lengths = "${sample}.${barcode}.posttrim_lengths.csv"

    """
    irma-core trimmer \\
        "${reads}" \\
        --output "${sample}_trimmed.fastq" \\
        --barcode-trim "${seq}" \\
        ${args} \\
        --pretrim-lengths-path "${pretrim_lengths}" \\
        --posttrim-lengths-path "${posttrim_lengths}" \\
        1> "${sample}.${barcode}.bartrim.stdout.log" \\
        2> "${sample}.${barcode}.bartrim.stderr.log"

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        irma-core: \$(irma-core --version |& sed '1!d ; s/irma-core //')
    END_VERSIONS
    """

    stub:
    def sample = meta.id
    def pretrim_lengths = "${sample}.${barcode}.pretrim_lengths.csv"
    def posttrim_lengths = "${sample}.${barcode}.posttrim_lengths.csv"

    """
    touch "${sample}_trimmed.fastq"
    touch "${pretrim_lengths}"
    touch "${posttrim_lengths}"
    touch "${sample}.${barcode}.bartrim.stdout.log"
    touch "${sample}.${barcode}.bartrim.stderr.log"

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        irma-core: \$(irma-core --version |& sed '1!d ; s/irma-core //')
    END_VERSIONS
    """
}
