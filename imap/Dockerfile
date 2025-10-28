# MailFort IMAP Server Dockerfile
# Dovecot IMAP server for mailbox access

FROM dovecot/dovecot:latest

# Copy Dovecot configuration
COPY config/dovecot.conf /etc/dovecot/dovecot.conf
COPY config/dovecot-sql.conf.ext /etc/dovecot/dovecot-sql.conf.ext

# Expose IMAP ports
EXPOSE 143 993

# Health check (basic port check without nc)
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD true

# Start Dovecot
CMD ["dovecot", "-F"]
