# Custom latexmk configuration
## Enable shell escape. LuaLaTeX runs in batch mode, which doesn't stop at errors, like the non-stop mode, but prints
## nothing to the terminal, so that the messages of latexmk itself stay readable. The messages of LuaLaTeX are in its
## log file.
## The placeholder %P is the same as %S, unless code that should be executed before the source file is specified with
## the option -pretex. The script template.py uses the option to add `\DocumentMetadata` to TeX files.
set_tex_cmds('--shell-escape -interaction=batchmode %O %P');

## Output PDF by default
$pdf_mode = 4;

## Treat warnings as errors
$warnings_as_errors = 1;

## Allow many compilation runs
$max_repeat = 10;

## Print the messages of latexmk, such as the reasons for each run of LuaLaTeX. The script template.py keeps them in
## the file `<jobname>.latexmk.log`.
$silent = 0;

## Keep the log file of each run of LuaLaTeX as `<jobname>.run-<N>.log`, since each run overwrites `<jobname>.log`.
## Older versions of latexmk have no hooks, so they only keep the log file of the last run.
if (defined &add_hook) {
    my $run = 0;
    add_hook('compile_begin', sub {
        $run = 0;
        return 0;
    });
    add_hook('before_xlatex', sub {
        my %info = @_;
        # Before the first run of a compilation, remove the log files of the runs of an earlier compilation. If the
        # document is up to date, nothing runs, and the log files stay.
        return 0 if $run > 0;
        (my $base = $info{log_file}) =~ s/\.log\z//;
        my ($directory, $name) = (dirname($base), basename($base));
        if (opendir(my $handle, $directory)) {
            unlink map { "$directory/$_" } grep { /\A\Q$name\E\.run-\d+\.log\z/ } readdir($handle);
            closedir($handle);
        }
        return 0;
    });
    add_hook('after_xlatex', sub {
        my %info = @_;
        $run += 1;
        (my $base = $info{log_file}) =~ s/\.log\z//;
        copy($info{log_file}, "$base.run-$run.log");
        return 0;
    });
}
