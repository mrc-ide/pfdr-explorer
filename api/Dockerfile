FROM node:26.14.0-alpine

WORKDIR /usr/src/api

COPY .npmrc package*.json ./

RUN npm ci

COPY --from=shared . /usr/src/shared

# Copy the rest of the source code.
COPY . .

# Build the project (assuming tsc is configured to output to the 'dist' folder)
RUN npm run build

# Start the application.
CMD ["npm", "start"]
