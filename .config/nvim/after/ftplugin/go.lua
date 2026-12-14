-- Go buffers: `:make` runs go vet and fills the quickfix list.
vim.cmd.compiler 'go'
vim.opt_local.makeprg = 'go vet ./...'
-- go vet prefixes type errors with "vet: "; without this the prefix is read as part of the file name.
vim.opt_local.errorformat:prepend 'vet: %f:%l:%c: %m'
